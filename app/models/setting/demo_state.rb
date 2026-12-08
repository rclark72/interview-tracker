# Settings while the Demo runs (onboarding spec, section 8). Loading it marks Settings as demo and
# puts in the browser's time zone; Reset demo and Set it up for real keep what the owner saved for
# real and put every other column back to its default. Set it up for real also gives back the
# time zone the owner had before the Demo.
class Setting
  module DemoState
    extend ActiveSupport::Concern

    class_methods do
      # What the owner saved for real: the LLM keys, with the model in use and what their tests
      # found, the Brandfetch client ID, and how far setup got, so the checklist opens where they
      # left it.
      def kept_through_demo
        [ *self::KEY_COLUMNS.values, *LlmKey.status_columns, :llm_model, :brandfetch_client_id,
          :setup_steps, :setup_step, :setup_finish_later_at, :time_zone_before_demo, :id, :created_at, :updated_at ]
      end
    end

    # Try it with demo data, before the demo loads in the browser's time zone.
    def demo_loaded!
      update!(demo_loaded: true, time_zone_before_demo: time_zone)
    end

    # Reset demo: everything but what the owner saved for real goes back to its default.
    def demo_reset!
      reset_unsaved!("demo_loaded" => true)
    end

    # Set it up for real: as Reset demo, out of the Demo and in the owner's own time zone again.
    def demo_left!
      reset_unsaved!("demo_loaded" => false, "time_zone" => time_zone_before_demo || self.class.column_defaults["time_zone"],
                     "time_zone_before_demo" => nil)
    end

    private

    def reset_unsaved!(changes)
      update!(self.class.column_defaults.except(*self.class.kept_through_demo.map(&:to_s)).merge(changes))
    end
  end
end
