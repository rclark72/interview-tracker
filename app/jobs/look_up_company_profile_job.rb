# Looks up one Company's Company profile (CompanyProfileLookup). A failed call is tried a few
# more times, then the profile says why it has nothing. The LLM key in use is checked again first,
# as it may have changed since the lookup was queued: with no key saved, while it is failing or
# while it is known not to search, the lookup is held back with no call (CompanyProfile.held_back!). A call refused because of the key (wrong
# key or no credits) has marked the key failing (LlmKey.refused!) and stops at once, with the
# profile failed because of the key, to be tried again once the key is fixed. A search refused for
# want of billing (a Gemini key without it) has marked the key unable to search, and the lookup is
# skipped, not failed.
class LookUpCompanyProfileJob < ApplicationJob
  ATTEMPTS = 3

  queue_as :default

  discard_on ActiveJob::DeserializationError

  retry_on LlmClient::Failed, CompanyProfileLookup::Failed, wait: :polynomially_longer, attempts: ATTEMPTS do |job, error|
    CompanyProfile.failed!(job.arguments.first, "The lookup failed #{ATTEMPTS} times. Last error: #{error.message.truncate(200)}")
  end

  def perform(company)
    return if CompanyProfile.held_back!(company)

    CompanyProfileLookup.call(company)
  rescue LlmClient::Failed => failure
    # Any other failure, or a refusal of a key replaced since, is tried again.
    raise unless failure.blamed?
    return CompanyProfile.skipped!(company, failure.provider) if failure.kind == :cant_search

    CompanyProfile.key_failed!(company, LlmKey.new(Setting.current, failure.provider))
  end
end
