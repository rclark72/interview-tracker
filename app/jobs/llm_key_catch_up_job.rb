# Catches up once the LLM key in use passes again (onboarding spec, section 7): the Emails that
# waited while it was failing are extracted, and the Company profile lookups it was refused are
# tried again. A lookup that found nothing reliable is left alone. Once the key is known to
# search, every Company without a profile is looked up too, the skipped ones included.
class LlmKeyCatchUpJob < ApplicationJob
  queue_as :default

  def perform
    ExtractUnprocessedEmailsJob.perform_later
    companies_to_look_up(Setting.current).find_each(&:look_up_profile_later)
  end

  private

  def companies_to_look_up(setting)
    refused = Company.where(id: CompanyProfile.failed_because_of_key.select(:company_id))
    return refused unless setting.llm_key_can_search == :yes

    refused
      .or(Company.where(id: CompanyProfile.skipped.select(:company_id)))
      .or(Company.where.not(id: CompanyProfile.select(:company_id)))
  end
end
