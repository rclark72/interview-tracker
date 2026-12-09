# Looks up one Contact profile's web findings (WebFindingsLookup; docs/contact-profiles-spec.md
# section 6), like LookUpCompanyProfileJob for Company profiles. The LLM key in use is checked again
# first: with no key saved, or while it is failing, the findings wait with no call, and catch up
# once the key passes a test (LlmKeyCatchUpJob); while it is known not to search they are skipped,
# with no warning anywhere but Settings. A call refused because of the key has marked it failing
# (LlmKey.refused!), and the findings wait too; a search refused for want of billing has marked it
# unable to search, and they are skipped. Anything else is tried a few more times, then the
# findings failed. Either way what was found before stays. Never in the Demo (section 11). When the
# owner said "Not them" first, the profile is gone and it finishes quietly.
class LookUpWebFindingsJob < ApplicationJob
  ATTEMPTS = 3

  queue_as :default

  discard_on ActiveJob::DeserializationError

  retry_on LlmClient::Failed, WebFindingsLookup::Failed, wait: :polynomially_longer, attempts: ATTEMPTS do |job, _error|
    job.arguments.first.update!(web_findings_status: :failed)
  end

  def perform(profile)
    return unless Demo.allows?(:look_up_on_the_web)

    case LlmKey.in_use.refusal(:lookup)
    when :not_saved, :failing then return profile.update!(web_findings_status: :waiting_for_key)
    when :cant_search then return profile.update!(web_findings_status: :skipped)
    end

    WebFindingsLookup.call(profile)
  rescue LlmClient::Failed => failure
    # Any other failure, or a refusal of a key replaced since, is tried again.
    raise unless failure.blamed?

    profile.update!(web_findings_status: failure.kind == :cant_search ? :skipped : :waiting_for_key)
  end
end
