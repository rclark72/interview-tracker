# Looks up one Company's Company profile (CompanyProfileLookup). A failed call is tried a few
# more times, then the profile says why it has nothing. With no LLM key saved yet it stops at
# once: the owner can look it up again once one is. A call refused because of the key (wrong key
# or no credits) also stops at once: it marks the key failing, and the profile as failed because
# of the key, to be tried again once the key is fixed. A search refused for want of billing (a
# Gemini key without it) marks the key as unable to search and the lookup as skipped, not failed;
# while the key in use is known not to search, a queued lookup is skipped with no call.
class LookUpCompanyProfileJob < ApplicationJob
  ATTEMPTS = 3

  queue_as :default

  discard_on ActiveJob::DeserializationError

  retry_on LlmClient::Failed, CompanyProfileLookup::Failed, wait: :polynomially_longer, attempts: ATTEMPTS do |job, error|
    job.failed(job.arguments.first, "The lookup failed #{ATTEMPTS} times. Last error: #{error.message.truncate(200)}")
  end

  rescue_from LlmClient::NotSetUp do |error|
    failed(arguments.first, "No LLM key is saved yet (#{error.message}). Save one in Settings, then look it up again.")
  end

  KEY_FAILURE_REASONS = {
    wrong_key: "%<provider>s doesn't recognise the LLM key.",
    no_credits: "The %<provider>s key has no credits."
  }.freeze

  def perform(company)
    setting = Setting.current
    return CompanyProfile.skipped!(company, setting.llm_provider) if setting.llm_key_cant_search?

    CompanyProfileLookup.call(company)
  rescue LlmClient::Failed => failure
    return cant_search(company, failure.provider) if failure.kind == :cant_search
    raise unless failure.key_failure

    Setting.current.llm_key_failing!(failure.provider, failure.key_failure)
    reason = format(KEY_FAILURE_REASONS.fetch(failure.key_failure), provider: Setting::LLM_PROVIDERS.fetch(failure.provider))
    failed(company, "The lookup was refused: #{reason}", key_failure: failure.key_failure)
  end

  def cant_search(company, provider)
    Setting.current.llm_key_cant_search!(provider)
    CompanyProfile.skipped!(company, provider)
  end

  def failed(company, reason, key_failure: nil)
    profile = company.profile || company.build_profile
    profile.update!(status: :failed, failure_reason: reason, key_failure:, looked_up_at: Time.current)
  end
end
