# Polls every Inbox that can be read, one after another, runs the Follow-up rules (FollowUpSweep)
# and the Quiet period (QuietPeriodSweep), then queues extraction for whatever is waiting. Runs
# every 15 minutes when SYNC_SCHEDULE is on (SyncSchedule) and on "Sync now".
# Inboxes with no password, or whose login was refused, are skipped. The first poll of an Inbox
# is its 2-month backfill.
class SyncInboxesJob < ApplicationJob
  queue_as :default
  # The next poll is never more than 15 minutes away, so a failed one isn't retried.
  sidekiq_options retry: false

  def perform
    Inbox.pollable.order(:id).each do |inbox|
      InboxPoll.call(inbox)
    rescue StandardError => error
      # One Inbox's bug mustn't stop the others being read.
      Rails.error.report(error, context: { inbox_id: inbox.id })
      inbox.update_columns(last_error: "Sync failed: #{error.message}".truncate(1_000))
    end

    # The owner's sent mail just read may close Follow-ups, and time has passed for the rest.
    FollowUpSweep.call
    # With the Follow-ups up to date, Opportunities whose Quiet period ran out become Ghosted. The
    # mail just read isn't extracted yet, so the sweep only looks up to the oldest of it.
    QuietPeriodSweep.call
    ExtractUnprocessedEmailsJob.perform_later
  end
end
