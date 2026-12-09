# What LinkedIn says about a Contact whose profile the owner has confirmed (Glossary: Contact
# profile; docs/contact-profiles-spec.md section 5). One per Contact, one per LinkedIn URL. Columns
# hold only what the tracker looks up or checks; experience, education, About and skills are read
# from the raw record, kept whole. The photo is a small copy, made at lookup time because
# LinkedIn's photo links expire. The owner can't edit it, only look it up again or say "Not them".
class ContactProfile < ApplicationRecord
  # looking_up: a lookup is under way, or waits to run. failed: see failure_reason, which is
  # ApifyClient::Failed::COULDNT_REACH_LINKEDIN, or the Apify key's fault (ApifyClient::Failed::KEY_FAILURES), to be
  # looked up again once the key works. A failure, or not_found, keeps the facts shown before.
  STATUSES = { looking_up: "looking_up", found: "found", not_found: "not_found", failed: "failed" }.freeze
  FAILURE_REASONS = ApifyClient::Failed::KINDS.map(&:to_s).freeze
  # Web findings (section 6), looked up after the profile arrives (WebFindingsLookup):
  # looking_up, found, skipped while the LLM key in use can't search (no warning), waiting_for_key
  # while no LLM key is saved or it is failing (LlmKeyCatchUpJob), or failed; nil when never looked
  # up, as in the Demo (section 11). Each lookup starts by clearing what an earlier one kept, so
  # they are replaced on Look up again even when the new one ends with none.
  WEB_FINDINGS_STATUSES = { looking_up: "looking_up", found: "found", skipped: "skipped",
                            waiting_for_key: "waiting_for_key", failed: "failed" }.freeze
  # What a refusal of the LLM key in use (LlmKey#refusal, LlmClient::Failed#refusal) does to them.
  WEB_FINDINGS_HELD_BACK = { not_saved: :waiting_for_key, failing: :waiting_for_key, cant_search: :skipped }.freeze
  # Facts filled by a lookup, all replaced by the next one, and cleared when a new URL is pasted.
  FACTS = %w[name headline location current_title current_company_name current_company_linkedin_url raw photo
             photo_content_type looked_up_at web_findings web_findings_status].freeze
  SKILLS_SHOWN = 10
  PROFILE_URL = %r{\A(?:https?://)?(?:[a-z0-9-]+\.)?linkedin\.com/in/([^/?#\s]+)}i

  belongs_to :contact

  enum :status, STATUSES, validate: true
  enum :web_findings_status, WEB_FINDINGS_STATUSES, prefix: :web_findings, validate: { allow_nil: true }

  validates :linkedin_url, presence: true, uniqueness: true
  validates :contact_id, uniqueness: true
  validates :failure_reason, inclusion: { in: FAILURE_REASONS, allow_nil: true }

  # Why a URL can't be confirmed for a Contact, said beside the paste box.
  class Refused < StandardError; end

  # Whether contact can be looked up on LinkedIn: someone at a Company on a proposed or scheduled
  # Interview (section 4), once an Apify key is saved. Never someone at an Agency. Section 4 also
  # counts a hiring manager on an open Opportunity who is on no Interview; that case is left for the
  # slice that shows people outside Interviews (the Company panel's People list, section 10).
  def self.eligible?(contact) = ApifyKey.saved? && eligible_ids([ contact ]).include?(contact.id)

  # The ids of those of contacts at a Company on a proposed or scheduled Interview, in one query,
  # for a page that shows many people. Leaves the Apify key to the caller.
  def self.eligible_ids(contacts)
    Contact.at_company.where(id: contacts).joins(:interviews).merge(Interview.open_status).distinct.pluck(:id).to_set
  end

  # Confirms the pasted URL as contact's Contact profile and starts the lookup. A paste counts as
  # confirmed, even of a URL once said to be not them. A new URL clears the facts the old one
  # brought, so they never show under it. Raises Refused for anything but a LinkedIn
  # profile address, or for one already another Contact's: two Contacts never share one (the
  # merge it calls for is section 8's).
  def self.paste!(contact, pasted)
    url = normalize_url(pasted) or raise Refused, "That isn't a LinkedIn profile address, such as linkedin.com/in/their-name"
    other = where(linkedin_url: url).where.not(contact:).first
    raise Refused, "This is already #{other.contact.display_name}" if other

    profile = contact.profile || contact.build_profile
    transaction do
      contact.rejected_linkedin_urls.where(linkedin_url: url).destroy_all
      profile.assign_attributes(FACTS.index_with(nil)) unless profile.linkedin_url == url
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

  # A lookup's answer, LinkedIn's record, replacing everything the profile held (section 5). photo
  # is the small copy, { bytes:, content_type: }, or nil.
  def replace_with!(record, photo:, looked_up_at:)
    self.raw = record
    current = current_position || {}
    update!(name: [ record["firstName"], record["lastName"] ].join(" ").squish.presence,
            headline: text_of(record["headline"]), location: text_of(record.dig("location", "linkedinText")),
            current_title: text_of(current["position"]), current_company_name: text_of(current["companyName"]),
            current_company_linkedin_url: text_of(current["companyLinkedinUrl"])&.chomp("/"),
            photo: photo&.fetch(:bytes), photo_content_type: photo&.fetch(:content_type),
            status: :found, failure_reason: nil, looked_up_at:)
  end

  # Looks up its web findings in the background (section 6), once the profile has arrived. What an
  # earlier lookup kept goes now, not when the new one lands.
  def look_up_web_findings_later
    update!(web_findings: nil, web_findings_status: :looking_up)
    LookUpWebFindingsJob.perform_later(self)
  end

  # Holds its web findings back, with no call, for refusal (WEB_FINDINGS_HELD_BACK): they wait
  # for the key, or are skipped while it can't search. Returns nil when there is no refusal.
  def web_findings_held_back!(refusal)
    update!(web_findings_status: WEB_FINDINGS_HELD_BACK.fetch(refusal)) if refusal
  end

  # Look up again (section 5): what it shows stays until the new answer replaces it all.
  def look_up_again!
    update!(status: :looking_up, failure_reason: nil)
    LookUpContactProfileJob.perform_later(self)
  end

  # Not them: deleted for good, photo, raw record and web findings included, and its URL remembered so it is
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
  def couldnt_reach_linkedin? = failed? && failure_reason == ApifyClient::Failed::COULDNT_REACH_LINKEDIN.to_s

  # What the Interview row says of the lookup, if anything (section 10): :looking_up,
  # :looking_up_again (while what it showed stays), :not_found, :couldnt_reach_linkedin or
  # :waiting_for_key.
  def display_state
    if looking_up? then shows_facts? ? :looking_up_again : :looking_up
    elsif not_found? then :not_found
    elsif couldnt_reach_linkedin? then :couldnt_reach_linkedin
    elsif waiting_for_key? then :waiting_for_key
    end
  end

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

  # What its web findings are looked up by (section 6, WebFindingsLookup): the name and current
  # Company, with the past Companies a source may name instead.
  def web_search_anchor
    lines = [ "Name: #{name}" ]
    lines << "Current job: #{[ current_title, current_company_name ].compact.join(' at ')}" if current_company_name
    past = past_experience.filter_map { _1[:company] }.uniq - [ current_company_name ]
    lines << "Past companies: #{past.join(', ')}" if past.any?
    lines.join("\n")
  end

  # Up to SKILLS_SHOWN skill names, in LinkedIn's order.
  def skills = entries("skills").filter_map { text_of(_1["name"]) }.first(SKILLS_SHOWN)

  # Whether LinkedIn's current company is neither the Contact's Company's name nor its Company
  # profile's LinkedIn page ("LinkedIn says they work at X").
  def works_elsewhere?
    company = contact.company
    return false unless company && current_company_name

    !company.known_on_linkedin_as?(name: current_company_name, linkedin_url: current_company_linkedin_url)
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
