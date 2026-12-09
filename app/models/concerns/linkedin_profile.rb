# What a Contact profile and the Owner profile share (docs/contact-profiles-spec.md sections 3 and
# 5): one LinkedIn profile address, normalised by the same rules, looked up with the full-profile
# actor (LinkedinProfileLookup), and stored the same way. Columns hold only what the tracker looks
# up or checks; experience, education, About and skills are read from the raw record, kept whole.
# The photo is a small copy, made at lookup time because LinkedIn's photo links expire.
module LinkedinProfile
  extend ActiveSupport::Concern

  # looking_up: a lookup is under way, or waits to run. failed: see failure_reason, which is
  # ApifyClient::Failed::COULDNT_REACH_LINKEDIN, or the Apify key's fault (ApifyClient::Failed::KEY_FAILURES), to be
  # looked up again once the key works. A failure, or not_found, keeps the facts shown before.
  STATUSES = { looking_up: "looking_up", found: "found", not_found: "not_found", failed: "failed" }.freeze
  FAILURE_REASONS = ApifyClient::Failed::KINDS.map(&:to_s).freeze
  # Facts filled by a lookup, all replaced by the next one, and cleared when the URL changes.
  FACTS = %w[name headline location current_title current_company_name current_company_linkedin_url raw photo
             photo_content_type looked_up_at].freeze
  SKILLS_SHOWN = 10
  URL_PREFIX = "https://www.linkedin.com/in/"
  PROFILE_URL = %r{\A(?:https?://)?(?:[a-z0-9-]+\.)?linkedin\.com/in/([^/?#\s]+)}i
  NOT_A_PROFILE = "That isn't a LinkedIn profile address, such as linkedin.com/in/their-name".freeze

  # Why a URL can't be used, said beside the box it was typed in.
  class Refused < StandardError; end

  included do
    enum :status, STATUSES, validate: true
    include ApifyCallFailure

    validates :linkedin_url, presence: true
    validates :failure_reason, inclusion: { in: FAILURE_REASONS, allow_nil: true }

    # The lookup failed for reason, one of FAILURE_REASONS. What the profile showed stays. Defined
    # on the class itself so it takes the place of the enum's failed!.
    def failed!(reason)
      update!(status: :failed, failure_reason: reason.to_s)
    end
  end

  class_methods do
    # A pasted LinkedIn profile address as https://www.linkedin.com/in/<slug>, with no query or
    # trailing slash, from any subdomain (section 4). nil for anything else.
    def normalize_url(pasted)
      slug = pasted.to_s.strip.match(PROFILE_URL)&.captures&.first
      "#{URL_PREFIX}#{slug.downcase.gsub(/%\h\h/, &:upcase)}" if slug
    end

    # The slug of a normalized LinkedIn profile address, as linkedin.com/in/<slug> shows it.
    def slug_of(url) = url.delete_prefix(URL_PREFIX)
  end

  # Points the profile at url, already normalised, ready for a lookup: a new URL clears the facts
  # the old one brought, so they never show under it.
  def assign_url(url)
    assign_attributes(FACTS.index_with(nil)) unless linkedin_url == url
    assign_attributes(linkedin_url: url, slug: self.class.slug_of(url),
                      status: :looking_up, failure_reason: nil)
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

  # Look up again (sections 3 and 5): what it shows stays until the new answer replaces it all.
  def look_up_again!
    update!(status: :looking_up, failure_reason: nil)
    look_up_later
  end

  # Called by LinkedinProfileLookup once a lookup has found the profile, after its transaction.
  # Nothing by default; a Contact profile looks up its web findings next (section 6).
  def arrived; end

  # Queues its lookup, on the job the including class names in its private lookup_job, as
  # LinkedinLookup.queue allows. While the Apify key is failing it waits for the key instead, with
  # no call (section 9): a confirm, a paste or Look up again still counts, and is looked up once a
  # test of the key passes. With no key saved nothing queues; it stays looking up until a new key
  # passes a test (ApifyKeyCatchUpJob).
  def look_up_later
    LinkedinLookup.queue(self, lookup_job)
  end

  # A lookup stopped before its call, as its person became an Agency recruiter (LinkedinLookup.run):
  # back to the facts it showed, if any; with none it is left as it was.
  def stopped!
    update!(status: :found, failure_reason: nil) if shows_facts?
  end

  # Whether a lookup has filled it, so its facts show whatever the latest lookup did.
  def shows_facts? = raw.present?

  # What the page says of the lookup, if anything (section 10): :looking_up, :looking_up_again
  # (while what it showed stays), :not_found, :couldnt_reach_linkedin or :waiting_for_key.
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

  # Up to SKILLS_SHOWN skill names, in LinkedIn's order.
  def skills = entries("skills").filter_map { text_of(_1["name"]) }.first(SKILLS_SHOWN)

  # What an Interviewer brief reads of it (section 7), as lines of text: the facts shown, with each
  # position's description, which the profile fold leaves out.
  def brief_facts
    lines = [ "Name: #{name}", ("Headline: #{headline}" if headline), ("Location: #{location}" if location) ]
    lines << "Experience, newest first:" if entries("experience").any?
    entries("experience").each do |entry|
      job = [ text_of(entry["position"]), text_of(entry["companyName"]) ].compact.join(" at ")
      lines << "- #{job}#{" (#{dates_of(entry)})" if dates_of(entry)}#{": #{text_of(entry["description"])}" if text_of(entry["description"])}"
    end
    education.each { lines << "Education: #{_1.values_at(:school, :degree, :field, :period).compact.join(', ')}" }
    lines << "About: #{about}" if about
    lines << "Skills: #{skills.join(', ')}" if skills.any?
    lines.compact.join("\n")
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
