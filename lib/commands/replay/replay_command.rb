module Rails::Command
  # bin/rails replay --prefilter-only
  #
  # Replays the labelled samples in SAMPLES_DIR (default ~/interview-tracker-samples) through the
  # app's own code. See Replay::PrefilterOnly and the release one spec, section 13.
  class ReplayCommand < Base
    class_option :prefilter_only, type: :boolean, default: false,
                 desc: "Run only the prefilter rules, with no LLM call. Exits 1 if any interview Email is stopped."

    desc "replay", "Replay the labelled email samples in SAMPLES_DIR through the app"
    def perform
      unless options[:prefilter_only]
        say_error "Only `bin/rails replay --prefilter-only` exists so far."
        exit 1
      end

      boot_application!
      exit prefilter_only
    end

    private

    def prefilter_only
      samples = Replay::Samples.new(Replay::Samples.dir)
      Replay::PrefilterOnly.new(samples, owner_addresses:).run
    rescue Replay::Error, SampleFetcher::Error => e
      say_error e.message
      1
    end

    # The owner's addresses mark their own sent mail: the sample fetcher's variables, and the
    # checkout's Inboxes, read only and only when its database file already exists.
    def owner_addresses
      from_env = ENV.values_at("GMAIL_ADDRESS", "FASTMAIL_ADDRESS").compact
      database = ActiveRecord::Base.connection_db_config.database
      return from_env unless database && File.exist?(database)

      from_env + (Inbox.table_exists? ? Inbox.pluck(:address) : [])
    end
  end
end
