# How far the owner has got with first-run setup (onboarding spec, sections 3 and 4): each step's
# state, the step the owner is on, when setup finished or was left for later (section 6), and
# whether the Demo is loaded.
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
    # The steps Continue completes and "N of 5 done" counts: all but Finish, which has its own
    # button (#123).
    CONTINUABLE_SETUP_STEPS = SETUP_STEPS.keys.excluding("finish").freeze
    SKIPPABLE_SETUP_STEPS = %w[llm logos].freeze
    # A step not yet done or skipped has no entry in setup_steps.
    SETUP_STEP_STATES = %w[done skipped].freeze

    # First run shows until setup finishes, is left for later or the Demo is loaded, and only on an
    # empty tracker.
    def first_run? = setup_unfinished? && setup_finish_later_at.nil? && self.class.tracker_empty?

    def setup_finished? = setup_finished_at?

    # Mail is read once setup finishes, and never while the Demo runs (onboarding spec, section 8).
    def reads_mail? = setup_finished? && Demo.allows?(:sync, self)

    # Neither set up nor the Demo: the Finish setting up banner shows.
    def setup_unfinished? = !setup_finished? && !Demo.running?(self)

    # Start reading my mail: marks setup finished and starts the Backfill, which only then reads
    # mail (SyncInboxesJob). Finishing needs one connected Inbox: false, with nothing done, without.
    def finish_setup!
      return false unless Inbox.connected.exists?

      update!(setup_finished_at: Time.current, setup_steps: setup_steps.merge("finish" => "done"))
      SyncInboxesJob.perform_later
      true
    end

    # Finish later: the owner goes to the tracker, which no longer sends them to the welcome.
    def finish_setup_later!
      update!(setup_finish_later_at: Time.current) unless setup_finish_later_at?
    end

    # done, skipped or not_yet.
    def setup_step_state(step) = setup_steps.fetch(step, "not_yet")

    # The step the owner is on: where they left off, else the first.
    def open_setup_step = SETUP_STEPS.key?(setup_step) ? setup_step : SETUP_STEPS.keys.first

    def setup_steps_done = CONTINUABLE_SETUP_STEPS.count { setup_step_state(_1) == "done" }

    # The steps the Finish setting up banner counts as left, in order, the first being next: those
    # not done (skipped ones included), First Inbox while no Inbox is connected even once continued
    # past, and Finish until setup finishes.
    def setup_steps_left
      SETUP_STEPS.keys.reject do |step|
        setup_step_state(step) == "done" && (step != "inbox" || Inbox.connected.exists?)
      end
    end

    # Opens a step, as Back, Change and Set up do; the owner comes back to it after leaving.
    def open_setup_step!(step)
      raise ArgumentError, "unknown setup step #{step}" unless SETUP_STEPS.key?(step)

      update!(setup_step: step)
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
      # read still counts as empty.
      def tracker_empty? = !Opportunity.exists? && !Inbox.with_mail_read.exists?
    end
  end
end
