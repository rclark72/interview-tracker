# What LinkedIn says about a Contact whose profile the owner has confirmed (Glossary: Contact
# profile; docs/contact-profiles-spec.md section 5). One per Contact, one per LinkedIn URL. Columns
# hold only what the tracker looks up or checks; experience, education, About and skills are read
# from the raw record, kept whole. The photo is a small copy, made at lookup time because
# LinkedIn's photo links expire. The owner can't edit it, only look it up again or say "Not them".
class ContactProfile < ApplicationRecord
  # looking_up: a lookup is under way, or waits to run. failed: see failure_reason, which is
  # couldnt_reach_linkedin, or the Apify key's fault (ApifyClient::Failed::KEY_FAILURES), to be
  # looked up again once the key works. A failure, or not_found, keeps the facts shown before.
  STATUSES = { looking_up: "looking_up", found: "found", not_found: "not_found", failed: "failed" }.freeze
  FAILURE_REASONS = ApifyClient::Failed::KINDS.map(&:to_s).freeze
  # Facts filled by a lookup, all replaced by the next one.
  FACTS = %w[name headline location current_title current_company_name current_company_linkedin_url raw photo photo_content_type].freeze
  SKILLS_SHOWN = 10
  PROFILE_URL = %r{\A(?:https?://)?(?:[a-z0-9-]+\.)?linkedin\.com/in/([^/?#\s]+)}i

  belongs_to :contact

  enum :status, STATUSES, validate: true

  validates :linkedin_url, presence: true, uniqueness: true
  validates :contact_id, uniqueness: true
  validates :failure_reason, inclusion: { in: FAILURE_REASONS, allow_nil: true }

  # Why a URL can't be confirmed for a Contact, said beside the paste box.
  class Refused < StandardError; end

  # Whether contact can be looked up on LinkedIn: someone at a Company on a proposed or scheduled
  # Interview (section 4), once an Apify key is saved. Never someone at an Agency.
  def self.eligible?(contact)
    ApifyKey.saved? && contact.employer_type == "Company" && contact.interviews.open_status.exists?
  end

  # Confirms the pasted URL as contact's Contact profile and starts the lookup. A paste counts as
  # confirmed, even of a URL once said to be not them. Raises Refused for anything but a LinkedIn
  # profile address, or for one already another Contact's: two Contacts never share one (the
  # merge it calls for is section 8's).
  def self.paste!(contact, pasted)
    url = normalize_url(pasted) or raise Refused, "That isn't a LinkedIn profile address, such as linkedin.com/in/their-name"
    other = where(linkedin_url: url).where.not(contact:).first
    raise Refused, "This is already #{other.contact.display_name}" if other

    profile = contact.profile || contact.build_profile
    transaction do
      contact.rejected_linkedin_urls.where(linkedin_url: url).destroy_all
      profile.update!(linkedin_url: url, slug: url.delete_prefix("https://www.linkedin.com/in/"),
                      status: :looking_up, failure_reason: nil)
    end
    profile.tap { LookUpContactProfileJob.perform_later(_1) }
  end

  # A pasted LinkedIn profile address as https://www.linkedin.com/in/<slug>, with no query or
  # trailing slash, from any subdomain (section 4). nil for anything else.
  def self.normalize_url(pasted)
    slug = pasted.to_s.strip.match(PROFILE_URL)&.captures&.first
    "https://www.linkedin.com/in/#{slug.downcase.gsub(/%\h\h/, &:upcase)}" if slug
  end

  # The lookup failed for reason, one of FAILURE_REASONS. What the profile showed stays.
  def failed!(reason)
    update!(status: :failed, failure_reason: reason.to_s)
  end

  # Look up again (section 5): what it shows stays until the new answer replaces it all.
  def look_up_again!
    update!(status: :looking_up, failure_reason: nil)
    LookUpContactProfileJob.perform_later(self)
  end

  # Not them: deleted for good, photo and raw record included, and its URL remembered so it is
  # never offered for this Contact again (ADR 0003).
  def not_them!
    transaction do
      contact.rejected_linkedin_urls.find_or_create_by!(linkedin_url:)
      destroy!
    end
  end

  # Whether a lookup has filled it, so its facts show whatever the latest lookup did.
  def shows_facts? = raw.present?

  def waiting_for_key? = failed? && ApifyClient::Failed::KEY_FAILURES.include?(failure_reason&.to_sym)
  def couldnt_reach_linkedin? = failed? && failure_reason == "couldnt_reach_linkedin"

  # When the current position started, as LinkedIn words it ("Jun 2026").
  def current_since = text_of(current_position&.dig("startDate", "text"))

  # Earlier positions, newest first: { title:, company:, dates: }.
  def past_experience
    entries("experience").reject { current?(_1) }.map do |entry|
      { title: text_of(entry["position"]), company: text_of(entry["companyName"]), dates: dates_of(entry) }
    end
  end

  # { school:, degree:, field:, period: }.
  def education
    entries("education").map do |entry|
      { school: text_of(entry["schoolName"]), degree: text_of(entry["degree"]), field: text_of(entry["fieldOfStudy"]),
        period: text_of(entry["period"]) }
    end
  end

  def about = text_of(raw.to_h["about"])

  # Up to SKILLS_SHOWN skill names, in LinkedIn's order.
  def skills = entries("skills").filter_map { text_of(_1["name"]) }.first(SKILLS_SHOWN)

  # Whether LinkedIn's current company is neither the Contact's Company's name nor its Company
  # profile's LinkedIn page ("LinkedIn says they work at X").
  def works_elsewhere?
    company = contact.employer if contact.employer_type == "Company"
    return false unless company && current_company_name

    linkedin = company.profile&.linkedin_url&.chomp("/")&.downcase
    current_company_name.casecmp(company.name.to_s.squish).nonzero? &&
      (linkedin.nil? || linkedin != current_company_linkedin_url&.downcase)
  end

  private

  def entries(key) = Array(raw.to_h[key]).grep(Hash)

  def current_position = entries("currentPosition").first || entries("experience").find { current?(_1) }

  def current?(entry) = entry.dig("endDate", "text") == "Present"

  def dates_of(entry)
    [ entry.dig("startDate", "text"), entry.dig("endDate", "text") ].filter_map { text_of(_1) }.join(" – ").presence
  end

  def text_of(value) = (value.squish.presence if value.is_a?(String))
end
