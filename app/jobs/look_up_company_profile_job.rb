# Looks up one Company's Company profile (CompanyProfileLookup). A failed call is tried a few
# more times, then the profile says why it has nothing. With no LLM key saved yet it stops at
# once: the owner can look it up again once one is.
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

  def perform(company)
    CompanyProfileLookup.call(company)
  end

  def failed(company, reason)
    profile = company.profile || company.build_profile
    profile.update!(status: :failed, failure_reason: reason, looked_up_at: Time.current)
  end
end
