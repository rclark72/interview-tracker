module Rails::Command
  # bin/rails replay [--model MODEL] [--fresh] [--since RUN]
  # bin/rails replay --prefilter-only
  #
  # Replays the labelled samples in SAMPLES_DIR (default ~/interview-tracker-samples) through the
  # app's own code; a full run also replays the synthetic Emails committed in replay/synthetic/. See Replay::FullRun, Replay::PrefilterOnly and the release one spec, section 13.
  class ReplayCommand < Base
    class_option :prefilter_only, type: :boolean, default: false,
                 desc: "Run only the prefilter rules, with no LLM call. Exits 1 if any interview Email is stopped."
    class_option :model, type: :string,
                 desc: "The model for this run, instead of the one in use in Settings."
    class_option :fresh, type: :boolean, default: false,
                 desc: "Call the LLM for every Email, reusing no saved answer."
    class_option :since, type: :string,
                 desc: "The saved run to list changes against, instead of the previous one."

    desc "replay", "Replay the labelled email samples in SAMPLES_DIR through the app"
    def perform
      boot_application!
      exit(options[:prefilter_only] ? prefilter_only : full_run)
    end

    private

    def prefilter_only
      samples = Replay::Samples.new(Replay::Samples.dir)
      Replay::PrefilterOnly.new(samples, owner_addresses:).run
    rescue Replay::Error, SampleFetcher::Error => e
      say_error e.message
      1
    end

    # Reads the model, keys and owner's addresses from the checkout's database, then replays the
    # samples and the synthetic Emails into an empty throwaway one.
    def full_run
      samples = Replay::Samples.new(Replay::Samples.dir)
      llm = LlmClient.new(setting: setting)
      addresses = owner_addresses
      Replay::ThrowawayDatabase.use do
        Replay::FullRun.new(samples, llm:, owner_addresses: addresses, synthetic: Replay::Samples.synthetic,
                            fresh: options[:fresh], since: options[:since]).run
      end
    rescue Replay::Error, SampleFetcher::Error => e
      say_error e.message
      1
    end

    # The checkout's Setting, unsaved, with --model in place of the model in use.
    def setting
      saved = real_database? && Setting.table_exists? ? Setting.current : Setting.new
      model = options[:model].presence || saved.llm_model
      raise Replay::Error, "No model is in use. Pick one in Settings, or pass --model." if model.blank?
      unless Setting::LLM_MODELS.key?(model)
        raise Replay::Error, "#{model} is not a model the app knows. Pick one of: #{Setting::LLM_MODELS.keys.join(', ')}."
      end

      saved.with_model(model)
    end

    # The owner's addresses mark their own sent mail: the sample fetcher's variables, and the
    # checkout's Inboxes, read only and only when its database file already exists.
    def owner_addresses
      from_env = ENV.values_at("GMAIL_ADDRESS", "FASTMAIL_ADDRESS").compact
      return from_env unless real_database?

      from_env + (Inbox.table_exists? ? Inbox.pluck(:address) : [])
    end

    def real_database?
      database = ActiveRecord::Base.connection_db_config.database
      database && File.exist?(database)
    end
  end
end
