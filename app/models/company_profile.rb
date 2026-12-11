# What the web says about a Company: logo, brand colour, what it does, size, funding and links,
# with the sources and when it was looked up (docs/adr/0001-company-profiles-from-the-web.md).
# The owner can't edit it, only say it is the wrong company and give the right website.
class CompanyProfile < ApplicationRecord
  # skipped: not looked up, because the LLM key in use is known not to search the web (a Gemini
  # key without billing). Looked up once the key can search. Only a Gemini key is ever found
  # unable to search (LlmClient::Failed.kind_of), so the reason reads "...your Gemini key" as the
  # onboarding spec words it; the provider is named rather than written in, as the key test's
  # can't-search copy is for every provider.
  STATUSES = { looking_up: "looking_up", found: "found", not_found: "not_found", failed: "failed", skipped: "skipped" }.freeze
  SKIPPED_REASON = "Company profile needs billing on your %<provider>s key.".freeze
  # Failed because of the LLM key, with the key's fix text headline (LlmKey#failure_headline).
  KEY_FAILURE_REASON = "Looked up once the %<provider>s key is fixed. %<headline>s".freeze
  # Not looked up, because no key is saved for the model in use.
  NOT_SAVED_REASON = "No LLM key is saved yet (no %<provider>s key is saved). Save one in Settings, then look it up again.".freeze
  # What the lookup was anchored on: the website the owner gave, the Company's email domain, or
  # its name alone.
  LOOKED_UP_BY = { website: "website", domain: "domain", name: "name" }.freeze
  OWNERSHIPS = { public: "public", private: "private" }.freeze

  # The fields a lookup fills, cleared when the owner says it is the wrong company.
  FACTS = %w[
    website linkedin_url summary description industry headcount headquarters founded_year
    ownership total_funding last_round last_round_on sources brand_colour
  ].freeze

  belongs_to :company

  # Once it knows the Company's LinkedIn page, the people there can be searched for on their own
  # (contact profiles spec, section 4).
  after_save_commit :search_people, if: -> { saved_change_to_linkedin_url? && linkedin_url.present? }

  enum :status, STATUSES, validate: true
  enum :looked_up_by, LOOKED_UP_BY, validate: { allow_nil: true }, prefix: true
  enum :ownership, OWNERSHIPS, validate: { allow_nil: true }, prefix: true

  normalizes :given_website, with: ->(website) { website.strip.presence }

  validates :key_failure, inclusion: { in: LlmClient::Failed::KEY_FAILURES.map(&:to_s), allow_nil: true }
  validates :brand_colour, format: { with: /\A#\h{6}\z/, allow_nil: true }
  validates :given_website, format: { with: %r{\A(https?://)?[a-z0-9-]+(\.[a-z0-9-]+)+(/\S*)?\z}i, allow_nil: true }

  # Lookups that failed because of the LLM key (wrong key or no credits, as key_failure), to try
  # again once it is fixed. A lookup that found nothing reliable is not one of them.
  scope :failed_because_of_key, -> { failed.where.not(key_failure: nil) }

  # The host of a website, without "www.", or nil.
  def self.host_of(website)
    return if website.blank?

    url = website.match?(%r{\A[a-z]+://}i) ? website : "https://#{website}"
    URI.parse(url).host&.downcase&.delete_prefix("www.")
  rescue URI::InvalidURIError
    nil
  end

  # Whether website is on one of these email domains: its host, without "www.", is one of them. A
  # subdomain either way may be another company under a parent's domain, so it shows no sameness.
  def self.website_on?(website, domains)
    host = host_of(website)
    host.present? && domains.include?(host)
  end

  # Whether website is near one of these email domains: on one of them, or a subdomain of one, or
  # one of them a subdomain of it. Enough for a lookup by email domain not to be Flagged
  # (flag_if_doubtful!), never for a Merge.
  def self.website_near?(website, domains)
    host = host_of(website)
    return false unless host

    domains.any? { |domain| host == domain || host.end_with?(".#{domain}") || domain.end_with?(".#{host}") }
  end

  # A LinkedIn page as host and path, without a subdomain, case, query or trailing slash, or nil. A
  # company, school or showcase page is cut to its slug, so its subpages (/about, /jobs) are the
  # same page.
  def self.linkedin_page_of(url)
    host = host_of(url)
    return unless host

    host = "linkedin.com" if host.end_with?(".linkedin.com")
    segments = URI.parse(url.match?(%r{\A[a-z]+://}i) ? url : "https://#{url}").path.to_s.downcase.split("/").compact_blank
    segments = segments.first(2) if host == "linkedin.com" && segments.first.in?(%w[company school showcase])
    "#{host}/#{segments.join('/')}" if segments.any?
  rescue URI::InvalidURIError
    nil
  end

  # The Company's profile, built if it has none yet.
  def self.of(company) = company.profile || company.build_profile

  # Marks the profile as being looked up, keeping what it showed until the new answer lands.
  def self.looking_up!(company)
    of(company).tap do |profile|
      profile.update!(status: :looking_up, failure_reason: nil, key_failure: nil)
    end
  end

  # Not looked up, because provider's key, the one in use, can't search. What the profile showed stays.
  def self.skipped!(company, provider)
    of(company).tap do |profile|
      profile.update!(status: :skipped, key_failure: nil,
                      failure_reason: format(SKIPPED_REASON, provider: Setting::LLM_PROVIDERS.fetch(provider)))
    end
  end

  # Holds a lookup back, with no LLM call, while the LLM key in use can't make it (LlmKey#refusal,
  # onboarding spec section 7): failed while no key is saved, for the owner to look it up again
  # once one is; failed because of the key while it is failing, to be tried again once it passes;
  # skipped while it is known not to search. refusal is the key's (LlmKey#refusal), or that of a
  # call it refused (LlmClient::Failed#refusal). Returns the profile when held back, else nil.
  def self.held_back!(company, key = LlmKey.in_use, refusal = key.refusal(:lookup))
    case refusal
    when :not_saved then failed!(company, format(NOT_SAVED_REASON, provider: key.name))
    when :failing then key_failed!(company, key)
    when :cant_search then skipped!(company, key.provider)
    end
  end

  # The lookup failed, for reason; key_failure says when the LLM key is to blame. What the profile
  # showed stays.
  def self.failed!(company, reason, key_failure: nil)
    of(company).tap do |profile|
      profile.update!(status: :failed, failure_reason: reason, key_failure:, looked_up_at: Time.current)
    end
  end

  # Failed because the LLM key is failing (LlmKey#failure: wrong key or no credits). Tried again
  # once the key passes (failed_because_of_key).
  def self.key_failed!(company, key)
    failed!(company, format(KEY_FAILURE_REASON, provider: key.name, headline: key.failure_headline), key_failure: key.failure)
  end

  # Every Company with no Company profile yet: those made before profiles existed. Only once an
  # LLM key is saved, as lookups run only then (onboarding spec, section 8); until then the
  # Companies show no profile, and a key's passing test looks them up (LlmKeyCatchUpJob).
  def self.look_up_missing_later
    return unless LlmKey.in_use.saved?

    Company.unmerged.where.missing(:profile).find_each(&:look_up_profile_later)
  end

  # The domain the logo is fetched for: the website's, else the Company's first email domain.
  def logo_domain
    self.class.host_of(website) || company.domain_names.first
  end

  # The owner says it is the wrong company. The facts go; a website, when given, anchors the
  # next lookup.
  def wrong_company!(given_website: nil)
    transaction do
      assign_attributes(FACTS.index_with { nil }.merge("sources" => []))
      update!(given_website:, status: :not_found, looked_up_by: nil, failure_reason: "You said it was the wrong company.")
      company.flags.where(change_kind: :profile, state: :open).destroy_all
    end
  end

  # Whether this Company profile shows other is the same Company: it gives a website on other's
  # email domains, or the same website or LinkedIn page as other's own trusted Company profile
  # (docs/adr/0004-every-merge-automatic-and-undoable.md, AutomaticCompanyMerge). Only a trusted
  # one shows anything.
  def shows_same_company?(other)
    return false unless trusted?

    self.class.website_on?(website, other.domain_names) || (other.profile&.trusted? && same_company_as?(other.profile))
  end

  # Whether another Company profile gives the same website or the same LinkedIn page.
  def same_company_as?(other)
    [ [ self.class.host_of(website), self.class.host_of(other.website) ],
      [ self.class.linkedin_page_of(linkedin_url), self.class.linkedin_page_of(other.linkedin_url) ] ]
      .any? { |mine, theirs| mine && mine == theirs }
  end

  # A found Company profile that no open Flag says may be the wrong company (flag_if_doubtful!).
  def trusted? = found? && !company.flags.open.profile.exists?

  # A lookup by name may have found a namesake; a website on none of the Company's email domains
  # may belong to another company. Either is Flagged for the owner, and isn't trusted until they
  # confirm it. The website the owner gave is never Flagged.
  def flag_if_doubtful!
    reason =
      if looked_up_by_name? then :profile_by_name
      elsif looked_up_by_domain? && !self.class.website_near?(website, company.domain_names) then :profile_website_mismatch
      end
    company.flags.create!(change_kind: :profile, reason:, after_value: website || company.name) if reason
  end

  def shows_facts?
    FACTS.excluding("sources", "brand_colour").any? { self[_1].present? }
  end

  private

  def search_people = company.contacts.find_each { LinkedinSearch.start_if_due(_1) }
end
