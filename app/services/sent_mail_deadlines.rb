# Closes Deadlines from the owner's own sent mail through the narrow sent-mail call (release one
# spec, sections 8 and 10). Other sent mail never goes to the LLM.
#
# A sent message is checked against an Opportunity that has an open Deadline, is not at a final
# Stage, and was asked for no later than the message was sent, when the message is in a thread
# linked to that Opportunity, or goes to its Company's or Agency's domains, one of its Contacts,
# or an applicant tracking system. Each pair is checked once per model and prompt, and left alone
# after ExtractUnprocessedEmailsJob::MAX_FAILURES failed calls.
class SentMailDeadlines
  def self.pending(setting: Setting.current)
    new(setting).pending
  end

  # Whether one sent message still waits to be checked against one Opportunity.
  def self.pending?(email, opportunity, setting: Setting.current)
    new(setting).pending(Email.where(id: email.id), FollowUp.where(opportunity:)).any?
  end

  # The related sent mail of one Inbox whose text is still to be fetched.
  def self.needing_source(inbox, setting: Setting.current)
    new(setting).related(inbox.emails.sent.where(raw_source: nil)).map(&:first).uniq
  end

  # Runs the call for one pair and closes the Deadlines it reports done. Returns the Extraction,
  # or nil when the Opportunity has no open Deadline left.
  def self.check(email, opportunity, **options)
    deadlines = opportunity.open_deadlines.to_a
    return if deadlines.empty?

    extraction = ExtractionCall.sent_mail(email, opportunity:, deadlines:, **options)
    if extraction.answered?
      ExtractionApplier::FollowUps.complete_deadlines!(opportunity, extraction.answer["completed_follow_ups"], email:)
    end
    extraction
  end

  def initialize(setting)
    @setting = setting
  end

  # [Email, Opportunity] pairs to check, oldest message first, from the given mail and Follow-ups.
  def pending(emails = Email.all, follow_ups = FollowUp.all)
    related(emails.sent.where.not(raw_source: nil), follow_ups).reject { |email, opportunity| done?(email, opportunity) }
  end

  def related(sent_mail, follow_ups = FollowUp.all)
    opportunities_with_deadlines(follow_ups).flat_map do |opportunity, asked_at|
      sent_mail.where(sent_at: asked_at..).order(:sent_at).select { related?(_1, opportunity) }.map { [ _1, opportunity ] }
    end
  end

  private

  # Each Opportunity with an open Deadline, with when its earliest open Deadline was asked for.
  def opportunities_with_deadlines(follow_ups)
    deadlines = follow_ups.open.deadline.joins(:opportunity).where.not(opportunities: { stage: Stage::FINAL })
                        .includes(:email, opportunity: [ { company: :domains }, { agency: :domains }, { contacts: :addresses } ])
    deadlines.group_by(&:opportunity).transform_values do |open|
      open.map { _1.email&.sent_at || _1.created_at }.min
    end
  end

  def related?(email, opportunity)
    linked_threads(opportunity).include?([ email.inbox_id, email.thread_key ]) ||
      email.recipient_addresses.any? { |address| belongs_to?(address, opportunity) }
  end

  def belongs_to?(address, opportunity)
    domain = address.split("@", 2).last
    domains = [ opportunity.company, opportunity.agency ].compact.flat_map(&:domain_names)
    domains.include?(domain) || ExcludedDomains.reason_for(domain) == :ats ||
      Contact.addresses_of(opportunity.contacts).include?(address)
  end

  def linked_threads(opportunity)
    @linked_threads ||= {}
    @linked_threads[opportunity.id] ||= opportunity.emails.pluck(:inbox_id, :thread_key).to_set
  end

  def done?(email, opportunity)
    calls = Extraction.sent_mail.where(email:, opportunity:, model: @setting.llm_model,
                                       prompt_version: Extraction::Prompt::VERSION)
    calls.answered.exists? || calls.where.not(error: nil).count >= ExtractUnprocessedEmailsJob::MAX_FAILURES
  end
end
