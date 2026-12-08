require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
# require "active_storage/engine"
require "action_controller/railtie"
# require "action_mailer/railtie"
# require "action_mailbox/engine"
# require "action_text/engine"
require "action_view/railtie"
require "action_cable/engine"
# require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

require_relative "../lib/encryption_keys_file"
require_relative "../lib/env_flag"
require_relative "../lib/branch_worktree"

module InterviewTracker
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets commands tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # Don't generate system test files.
    config.generators.system_tests = nil
    config.generators.test_framework :rspec

    config.active_job.queue_adapter = :sidekiq

    # In a branch worktree, read the ports bin/branch wrote to .env.
    BranchWorktree.load_env(config.root)

    # The 15-minute sync runs only when SYNC_SCHEDULE is on. It defaults to on
    # in the main checkout and off in branch worktrees made by bin/branch, so
    # only one checkout polls the inboxes. Nothing is scheduled yet.
    config.x.sync_schedule = EnvFlag.enabled?(
      "SYNC_SCHEDULE", default: !BranchWorktree.linked?(config.root)
    )

    # Encryption keys come from ~/.config/interview-tracker/encryption.env,
    # written once by bin/setup. The test environment sets its own keys.
    unless Rails.env.test?
      if (keys = EncryptionKeysFile.read)
        config.active_record.encryption.primary_key = keys[:primary_key]
        config.active_record.encryption.deterministic_key = keys[:deterministic_key]
        config.active_record.encryption.key_derivation_salt = keys[:key_derivation_salt]
      end
    end
  end
end
