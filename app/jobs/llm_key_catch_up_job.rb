# Catches up once the LLM key in use passes again (onboarding spec, section 7): the Emails that
# waited while it was failing are extracted, and the Company profile lookups it was refused are
# tried again. A lookup that found nothing reliable is left alone. Once the key is known to
# search, every Company without a profile is looked up too, the skipped ones included. Web findings
# about Contacts catch up the same way (contact profiles spec, section 6): those that waited for the
# key, and once it is known to search, the skipped ones; then the Interviewer briefs that waited
# (section 7).
# It is queued once for each test the key in use passes (LlmKey#catch_up_due?), not as soon as
# a key is saved, so a new key that turns out to have no credits catches up on nothing. The key is
# checked again when it runs: one that failed again since catches up on nothing either. In the
# Demo only the Company profile lookups run, so saving a key looks up every demo Company once
# (onboarding spec, section 8); its Emails are never extracted, no Contact is looked up on the
# web, and no Interviewer brief is written.
class LlmKeyCatchUpJob < ApplicationJob
  queue_as :default

  def perform
    key = LlmKey.in_use
    return unless key.works?

    ExtractUnprocessedEmailsJob.perform_later
    companies_to_look_up(key).find_each(&:look_up_profile_later)
    web_findings_to_look_up(key).find_each(&:look_up_web_findings_later) if Demo.allows?(:look_up_on_the_web)
    briefs_to_write.find_each(&:write_later) if Demo.allows?(:write_briefs)
  end

  private

  # Briefs that waited for the key, but for those whose web findings were just queued again: those
  # write them once they land.
  def briefs_to_write
    InterviewerBrief.waiting_for_key.where.not(contact_profile: ContactProfile.web_findings_looking_up)
  end

  def web_findings_to_look_up(key)
    waiting = ContactProfile.found.web_findings_waiting_for_key
    return waiting unless key.searches?

    waiting.or(ContactProfile.found.web_findings_skipped)
  end

  def companies_to_look_up(key)
    refused = Company.where(id: CompanyProfile.failed_because_of_key.select(:company_id))
    return refused unless key.searches?

    refused
      .or(Company.where(id: CompanyProfile.skipped.select(:company_id)))
      .or(Company.where.not(id: CompanyProfile.select(:company_id)))
  end
end
