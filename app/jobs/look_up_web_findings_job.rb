# Looks up one Contact profile's web findings (WebFindingsLookup; docs/contact-profiles-spec.md
# section 6), like LookUpCompanyProfileJob for Company profiles. The LLM key in use is checked again
# first: with no key saved, or while it is failing, the findings wait with no call, and catch up
# once the key passes a test (LlmKeyCatchUpJob); while it is known not to search they are skipped,
# with no warning anywhere but Settings. A call refused because of the key has marked it failing
# (LlmKey.refused!), and the findings wait too; a search refused for want of billing has marked it
# unable to search, and they are skipped (ContactProfile#web_findings_held_back! either way).
# Anything else is tried a few more times, then the findings failed. The lookup started by clearing
# what was found before (ContactProfile#look_up_web_findings_later), so none of these leaves old
# findings. Each outcome then writes the Contact's Interviewer briefs (section 7). Never in the
# Demo (section 11): one queued before the Demo started is not looked up at all. When the owner
# said "Not them" first, the profile is gone and it finishes quietly.
class LookUpWebFindingsJob < ApplicationJob
  ATTEMPTS = 3

  queue_as :default

  discard_on ActiveJob::DeserializationError

  retry_on LlmClient::Failed, WebFindingsLookup::Failed, wait: :polynomially_longer, attempts: ATTEMPTS do |job, _error|
    profile = job.arguments.first
    profile.update!(web_findings_status: :failed)
    write_briefs_after(profile)
  end

  # Its Interviewer briefs are written next (section 7), whatever was found: none while the key
  # can't search, and those that wait for the key wait too.
  def self.write_briefs_after(profile)
    InterviewerBriefs.write_later(profile) if ContactProfile.exists?(profile.id)
  end

  def perform(profile)
    return profile.update!(web_findings_status: nil) unless Demo.allows?(:look_up_on_the_web)

    look_up(profile)
    self.class.write_briefs_after(profile)
  end

  private

  def look_up(profile)
    return if profile.web_findings_held_back!(LlmKey.in_use.refusal(:lookup))

    WebFindingsLookup.call(profile)
  rescue LlmClient::Failed => failure
    # Any other failure, or a refusal of a key replaced since, is tried again.
    raise unless failure.blamed?

    profile.web_findings_held_back!(failure.refusal)
  end
end
