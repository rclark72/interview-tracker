# Looks up one LinkedIn profile (LinkedinProfile, with LinkedinProfileLookup), like
# LookUpCompanyProfileJob for Company profiles (docs/contact-profiles-spec.md sections 3 and 5).
# LookUpContactProfileJob and LookUpOwnerProfileJob are this job under their own names, so the queue
# says whose profile it is. When it couldn't reach LinkedIn it is tried a few more times, then the
# profile says so. When the Apify key is to blame (a wrong key or no credit), the call has marked
# the key failing and the profile waits for the key, with no retry; while the key is already
# failing, it waits with no call at all. Either way what the profile showed stays. Nothing is looked
# up in the Demo (ADR 0003), nor once the Apify key is removed: the lookup is left where it was, and
# runs once a new key passes its test (ApifyKeyCatchUpJob). When the profile was deleted or given
# another URL while it ran, it finishes quietly; the Apify run is deleted all the same.
class LookUpLinkedinProfileJob < ApplicationJob
  ATTEMPTS = 3

  queue_as :default

  discard_on ActiveJob::DeserializationError
  # Deleted, or given another URL, while the lookup ran (LinkedinProfileLookup).
  discard_on LinkedinProfileLookup::Gone

  retry_on ApifyClient::Failed, wait: :polynomially_longer, attempts: ATTEMPTS do |job, _error|
    job.arguments.first.failed!(ApifyClient::Failed::COULDNT_REACH_LINKEDIN)
  end

  def perform(profile)
    return unless Demo.allows?(:look_up_on_linkedin)

    key = ApifyKey.new
    return unless key.saved?
    return profile.failed!(key.failure) if key.failing?

    LinkedinProfileLookup.call(profile)
  rescue ApifyClient::Failed => failure
    # A refusal of a key replaced since is tried again, as is anything else.
    raise unless failure.blamed?

    profile.failed!(failure.key_failure)
  end
end
