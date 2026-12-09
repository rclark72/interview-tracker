# Looks up one Contact profile with Apify's full-profile actor (docs/contact-profiles-spec.md
# section 5) and replaces everything it held: the columns, the raw record and the photo. An empty
# dataset means LinkedIn has no profile at that address, and what the profile showed stays, its
# looked-up time too. LinkedIn's name fills the Contact's name only when it is blank. A profile that
# arrived then has its web findings looked up (section 6, LookUpWebFindingsJob). Raises
# ApifyClient::Failed, or Gone when Not them deleted the profile while the actor ran.
class ContactProfileLookup
  MODE = "Profile details no email ($4 per 1k)".freeze

  class Gone < StandardError; end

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
    photo = @photo.call(record) if record.is_a?(Hash)
    profile.transaction do
      still_there!(profile)
      next profile.update!(status: :not_found, failure_reason: nil) unless record.is_a?(Hash)

      profile.replace_with!(record, photo:, looked_up_at: @clock.call)
      contact = profile.contact
      contact.update!(name: profile.name) if contact.name.blank? && profile.name.present?
    end
    profile.look_up_web_findings_later if profile.found?
    profile
  end

  private

  def still_there!(profile)
    profile.lock!
  rescue ActiveRecord::RecordNotFound
    raise Gone, "Contact profile #{profile.id} was deleted while it was looked up"
  end
end
