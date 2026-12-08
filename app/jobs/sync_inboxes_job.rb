# Polls every Inbox that can be read, one after another, runs the Follow-up rules and the Quiet
# period (EmailProcessing#tick), then queues extraction for whatever is waiting. Runs
# every 15 minutes when SYNC_SCHEDULE is on (SyncSchedule) and on "Sync now".
# Inboxes with no password, or whose login was refused, are skipped. The first poll of an Inbox
# is its 2-month Backfill. Nothing is read until setup finishes (Inbox.to_poll): Start reading my
# mail starts the first Backfill (onboarding spec, section 6). Nothing is read in the Demo either.
class SyncInboxesJob < ApplicationJob
  queue_as :default
  # The next poll is never more than 15 minutes away, so a failed one isn't retried.
  sidekiq_options retry: false

  def perform
    return unless Setting.current.reads_mail?

    Inbox.to_poll.each do |inbox|
      InboxPoll.call(inbox)
    rescue StandardError => error
      # One Inbox's bug mustn't stop the others being read.
      Rails.error.report(error, context: { inbox_id: inbox.id })
      inbox.update_columns(last_error: "Sync failed: #{error.message}".truncate(1_000))
    end

    # The owner's sent mail just read may close Follow-ups, and time has passed for the rest. The
    # mail just read isn't extracted yet, so the Quiet period only looks up to the oldest of it.
    EmailProcessing.new.tick
    ExtractUnprocessedEmailsJob.perform_later
  end
end
