# Looks up one Contact profile with Apify's full-profile actor (docs/contact-profiles-spec.md
# section 5) and replaces everything it held: the columns, the raw record and the photo. An empty
# dataset means LinkedIn has no profile at that address, and what the profile showed stays.
# LinkedIn's name fills the Contact's name only when it is blank. Raises ApifyClient::Failed.
class ContactProfileLookup
  MODE = "Profile details no email ($4 per 1k)".freeze

  def self.call(profile, **options)
    new(**options).call(profile)
  end

  def initialize(client: ApifyClient.new, photo: ContactProfilePhoto.new, clock: -> { Time.current })
    @client = client
    @photo = photo
    @clock = clock
  end

  def call(profile)
    record = @client.run(ApifyClient::PROFILE_ACTOR, { profileScraperMode: MODE, queries: [ profile.linkedin_url ] }).first
    return profile.update!(status: :not_found, failure_reason: nil, looked_up_at: @clock.call) unless record.is_a?(Hash)

    photo = @photo.call(record)
    profile.transaction do
      profile.update!(**facts(record), photo: photo&.fetch(:bytes), photo_content_type: photo&.fetch(:content_type),
                      raw: record, status: :found, failure_reason: nil, looked_up_at: @clock.call)
      contact = profile.contact
      contact.update!(name: profile.name) if contact.name.blank? && profile.name.present?
    end
    profile
  end

  private

  def facts(record)
    current = Array(record["currentPosition"]).first || {}
    {
      name: [ record["firstName"], record["lastName"] ].join(" ").squish.presence,
      headline: text(record["headline"]),
      location: text(record.dig("location", "linkedinText")),
      current_title: text(current["position"]),
      current_company_name: text(current["companyName"]),
      current_company_linkedin_url: text(current["companyLinkedinUrl"])&.chomp("/")
    }
  end

  def text(value) = (value.squish.presence if value.is_a?(String))
end
