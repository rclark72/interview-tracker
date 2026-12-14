# Looks up one Company's Company profile (CompanyProfileLookup). A failed call is tried a few
# more times, then the profile says why it has nothing. The call is made through the LLM key in use
# (KeyStatus#use), checked again as it may have changed since the lookup was queued: with no key
# saved or while it is failing, the lookup is held back with no call (CompanyProfile.held_back!). A
# call refused because of the key (wrong key or no credits) has marked the key failing and stops at
# once, with the profile failed because of the key, to be tried again once the key is fixed.
class LookUpCompanyProfileJob < ApplicationJob
  ATTEMPTS = 3

  queue_as :default

  discard_on ActiveJob::DeserializationError

  retry_on LlmClient::Failed, CompanyProfileLookup::Failed, wait: :polynomially_longer, attempts: ATTEMPTS do |job, error|
    CompanyProfile.failed!(job.arguments.first, "The lookup failed #{ATTEMPTS} times. Last error: #{error.message.truncate(200)}")
  end

  def perform(company)
    LlmKey.in_use.use(:lookup, hold_back: ->(refusal, key) { CompanyProfile.held_back!(company, key, refusal) }) do
      CompanyProfileLookup.call(company)
    end
  end
end
