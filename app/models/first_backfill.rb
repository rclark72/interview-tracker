# An Inbox's first Backfill as the banner shows it (onboarding spec, section 6): running from
# setup's Finish until its two months of mail are read and the LLM has read what passed the
# filter. With no LLM key it ends once the mail is read, and its Emails wait for a key.
class FirstBackfill
  attr_reader :inbox

  def self.running
    return [] unless Setting.current.setup_finished?

    Inbox.pollable.order(:id).map { new(_1) }.select(&:running?)
  end

  def initialize(inbox)
    @inbox = inbox
  end

  def running?
    !inbox.first_backfilled_at? || (Setting.current.llm_ready? && EmailProcessing.new.waiting_among(emails).exists?)
  end

  # Emails decided so far, by the filter or the LLM, of about the total: more may still arrive.
  def read = emails.where.not(processing_state: :unprocessed).count
  def total = emails.count

  private

  # The incoming mail it brought in: everything until the mail is read, then what came by then.
  def emails
    incoming = inbox.emails.incoming
    inbox.first_backfilled_at? ? incoming.where(created_at: ..inbox.first_backfilled_at) : incoming
  end
end
