# Each checkout runs its own Redis. REDIS_URL wins; otherwise REDIS_PORT
# (set per branch worktree) picks the port.
redis_url = ENV.fetch("REDIS_URL") { "redis://127.0.0.1:#{ENV.fetch("REDIS_PORT", 6379)}/0" }

Sidekiq.configure_server do |config|
  config.redis = { url: redis_url }

  # The 15-minute poll lives in the Sidekiq process, so it runs only while the app does.
  schedule = nil
  config.on(:startup) do
    schedule = SyncSchedule.start(enabled: Rails.configuration.x.sync_schedule) { SyncInboxesJob.perform_later }
  end
  config.on(:shutdown) { schedule&.shutdown }
end
Sidekiq.configure_client { |config| config.redis = { url: redis_url } }
