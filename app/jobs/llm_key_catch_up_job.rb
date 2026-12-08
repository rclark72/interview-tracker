# Catches up once the LLM key in use passes again (onboarding spec, section 7): the Emails that
# waited while it was failing are extracted, and the Company profile lookups it was refused are
# tried again. A lookup that found nothing reliable is left alone.
class LlmKeyCatchUpJob < ApplicationJob
  queue_as :default

  def perform
    ExtractUnprocessedEmailsJob.perform_later
    Company.where(id: CompanyProfile.failed_because_of_key.select(:company_id)).find_each(&:look_up_profile_later)
  end
end
