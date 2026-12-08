# The first Backfill after setup as the banner shows it (onboarding spec, section 6): one per Inbox
# connected by Start reading my mail, running until its two months of mail are read and the LLM has
# read what passed the filter. While extraction doesn't run, with no LLM key or one that is failing
# (onboarding spec, section 7), it ends once the mail is read: its Emails wait for a key, and the
# LLM key banners say so. Inboxes added later in Settings get no banner.
class FirstBackfill
  attr_reader :inbox

  def self.running
    finished_at = Setting.current.setup_finished_at or return []

    Inbox.to_poll.where(created_at: ..finished_at).map { new(_1) }.select(&:running?)
  end

  def initialize(inbox)
    @inbox = inbox
  end

  def running?
    !inbox.first_backfilled_at? ||
      (Setting.current.extraction_runs? && EmailProcessing.any_waiting_among?(inbox.first_backfill_emails))
  end

  # Emails decided so far, by the filter or the LLM, of about the total: more may still arrive.
  def decided_count = inbox.first_backfill_emails.where.not(processing_state: :unprocessed).count
  def email_count = inbox.first_backfill_emails.count
end
