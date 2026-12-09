# Looks up one Contact profile or the Owner profile (LinkedinProfile) with Apify's full-profile
# actor (docs/contact-profiles-spec.md sections 3 and 5) and replaces everything it held: the
# columns, the raw record and the photo. An empty dataset means LinkedIn has no profile at that
# address, and what the profile showed stays, its looked-up time too. A profile found is then told
# it arrived (LinkedinProfile#arrived: a Contact profile looks up its web findings, section 6).
# Raises ApifyClient::Failed, or Gone when the profile was deleted while the actor ran (Not them, or
# the owner clearing their URL).
class LinkedinProfileLookup
  MODE = "Profile details no email ($4 per 1k)".freeze

  class Gone < StandardError; end

  def self.call(profile, **options)
    new(**options).call(profile)
  end

  def initialize(client: ApifyClient.new, photo: LinkedinProfilePhoto.new, clock: -> { Time.current })
    @client = client
    @photo = photo
    @clock = clock
  end

  def call(profile)
    url = profile.linkedin_url
    record = @client.run(ApifyClient::PROFILE_ACTOR, { profileScraperMode: MODE, queries: [ url ] }).first
    photo = @photo.call(record) if record.is_a?(Hash)
    profile.transaction do
      still_there!(profile, url)
      next profile.update!(status: :not_found, failure_reason: nil) unless record.is_a?(Hash)

      profile.replace_with!(record, photo:, looked_up_at: @clock.call)
    end
    profile.arrived if profile.found?
    profile
  end

  private

  def still_there!(profile, url)
    profile.lock!
    raise Gone, "#{profile.class} #{profile.id} now has another URL" unless profile.linkedin_url == url
  rescue ActiveRecord::RecordNotFound
    raise Gone, "#{profile.class} #{profile.id} was deleted while it was looked up"
  end
end
