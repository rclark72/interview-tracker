# Each checkout runs its own Redis. REDIS_URL wins; otherwise REDIS_PORT
# (set per branch worktree) picks the port.
redis_url = ENV.fetch("REDIS_URL") { "redis://127.0.0.1:#{ENV.fetch("REDIS_PORT", 6379)}/0" }

Sidekiq.configure_server { |config| config.redis = { url: redis_url } }
Sidekiq.configure_client { |config| config.redis = { url: redis_url } }
