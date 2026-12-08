# Looks up one Company's Company profile (CompanyProfileLookup). A failed call is tried a few
# more times, then the profile says why it has nothing. With no LLM key saved yet it stops at
# once: the owner can look it up again once one is. A call refused because of the key (wrong key
# or no credits) also stops at once: it marks the key failing, and the profile as failed because
# of the key, to be tried again once the key is fixed. A search refused for want of billing (a
# Gemini key without it) marks the key as unable to search and the lookup as skipped, not failed.
# While the key in use is failing or known not to search, a queued lookup is held back with no
# call (CompanyProfile.held_back!).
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

  def self.key_failure_reason(provider, failure)
    "The lookup was refused: #{format(KEY_FAILURE_REASONS.fetch(failure.to_sym), provider: Setting::LLM_PROVIDERS.fetch(provider))}"
  end

  def perform(company)
    return if CompanyProfile.held_back!(company)

    CompanyProfileLookup.call(company)
  rescue LlmClient::Failed => failure
    # Any other failure, or a refusal of a key replaced since, is tried again.
    raise unless Setting.current.llm_call_failed!(failure)
    return CompanyProfile.skipped!(company, failure.provider) if failure.kind == :cant_search

    failed(company, self.class.key_failure_reason(failure.provider, failure.key_failure), key_failure: failure.key_failure)
  end

  def failed(company, reason, key_failure: nil)
    CompanyProfile.failed!(company, reason, key_failure:)
  end
end
