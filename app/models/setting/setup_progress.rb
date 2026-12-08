# How far the owner has got with first-run setup (onboarding spec, sections 3 and 4): each step's
# state, the step the owner is on, when setup finished, and whether the Demo is loaded.
class Setting
  module SetupProgress
    extend ActiveSupport::Concern

    # The checklist's steps, in order. Finish is the last; the others count towards "N of 5 done".
    SETUP_STEPS = {
      "time_zone" => "Time zone",
      "mail" => "Your mail and what it costs",
      "llm" => "LLM key",
      "inbox" => "First Inbox",
      "logos" => "Company logos",
      "finish" => "Finish"
    }.freeze
    SKIPPABLE_SETUP_STEPS = %w[llm logos].freeze
    # A step not yet done or skipped has no entry in setup_steps.
    SETUP_STEP_STATES = %w[done skipped].freeze

    # First run shows until setup finishes or the Demo is loaded, and only on an empty tracker.
    def first_run? = setup_finished_at.nil? && !demo_loaded? && self.class.tracker_empty?

    # done, skipped or not_yet.
    def setup_step_state(step) = setup_steps.fetch(step, "not_yet")

    # The step the owner is on: where they left off, else the first.
    def open_setup_step = SETUP_STEPS.key?(setup_step) ? setup_step : SETUP_STEPS.keys.first

    def setup_steps_done = SETUP_STEPS.keys.excluding("finish").count { setup_step_state(_1) == "done" }

    # Opens a step, as Back, Change and Set up do; the owner comes back to it after leaving.
    def open_setup_step!(step)
      update!(setup_step: SETUP_STEPS.fetch(step) && step)
    end

    # Marks a step done or skipped and opens the one after it.
    def complete_setup_step!(step, state)
      raise ArgumentError, "unknown setup step state #{state}" unless SETUP_STEP_STATES.include?(state)
      raise ArgumentError, "#{step} can't be skipped" if state == "skipped" && !SKIPPABLE_SETUP_STEPS.include?(step)

      keys = SETUP_STEPS.keys
      update!(setup_steps: setup_steps.merge(step => state), setup_step: keys[keys.index(step) + 1] || step)
    end

    class_methods do
      # The model choosing a provider on the checklist puts in use: its first. Settings keeps the
      # full model picker.
      def setup_model_for(provider) = LLM_MODELS.find { |_, model| model[:provider] == provider }.first

      # No Opportunities and no Inbox with mail read. An Inbox with a saved password and no mail
      # read still counts as empty. Every Email belongs to an Inbox.
      def tracker_empty? = !Opportunity.exists? && !Email.exists?
    end
  end
end
