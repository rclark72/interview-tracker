# Each checkout runs its own Redis. REDIS_URL wins; otherwise REDIS_PORT
# (set per branch worktree) picks the port.
redis_url = ENV.fetch("REDIS_URL") { "redis://127.0.0.1:#{ENV.fetch("REDIS_PORT", 6379)}/0" }

Sidekiq.configure_server do |config|
  config.redis = { url: redis_url }

  # Extraction runs one Email at a time, in the order queued (see ExtractEmailJob). App classes
  # aren't loaded yet here, so the queue is named rather than read from the job.
  config.capsule("extraction") do |capsule|
    capsule.concurrency = 1
    capsule.queues = %w[extraction]
  end

  # The 15-minute poll lives in the Sidekiq process, so it runs only while the app does.
  schedule = nil
  config.on(:startup) do
    schedule = SyncSchedule.start(enabled: Rails.configuration.x.sync_schedule) { SyncInboxesJob.perform_later }
    # Companies made before Company profiles existed are looked up once. Like the poll, not in
    # branch worktrees, which would pay for the same lookups again.
    CompanyProfile.look_up_missing_later if Rails.configuration.x.sync_schedule
    # The one-time pass over the duplicates already in the tracker, once a migration marked it due
    # (MergeSureDuplicatesJob). Every checkout runs it on its own tracker.
    MergeSureDuplicatesJob.queue_if_due
  end
  config.on(:shutdown) { schedule&.shutdown }
end
Sidekiq.configure_client { |config| config.redis = { url: redis_url } }
