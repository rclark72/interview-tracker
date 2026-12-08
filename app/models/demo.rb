# Running and leaving the Demo (onboarding spec, section 8). "Try it with demo data" loads it on an
# empty tracker and marks Settings as demo; Reset demo loads it again with fresh dates; Set it up
# for real wipes it and leaves demo mode. Both ways out keep what the owner saved for real: the LLM
# keys (with the model in use and what their tests found), the Brandfetch client ID, an Inbox with
# no mail read and how far setup got, so the checklist opens where they left it. The rest of
# Settings goes back to its defaults.
#
# The Demo is only ever loaded on an empty tracker, so every row but Settings and an Inbox with no
# mail read (one left from an unfinished setup) is demo data, and wiping it empties every table.
module Demo
  # Kept by wiping: Settings, which Demo.leave! resets itself, and Inboxes, of which only the demo's
  # own goes.
  KEPT_TABLES = %w[settings inboxes schema_migrations ar_internal_metadata].freeze
  # The Settings columns leaving keeps; every other one goes back to its default.
  KEPT_SETTINGS = [
    *Setting::KEY_COLUMNS.values.map(&:to_s),
    *Setting::LLM_PROVIDERS.keys.flat_map { [ "#{_1}_key_failure", "#{_1}_key_can_search" ] },
    "llm_model", "brandfetch_client_id", "setup_steps", "setup_step", "setup_finish_later_at",
    "id", "created_at", "updated_at"
  ].freeze

  module_function

  # Loads the Demo in the browser's time zone, only on an empty tracker. False, with nothing
  # loaded, otherwise.
  def start!(time_zone:)
    setting = Setting.current
    return false if setting.demo_loaded? || !Setting.tracker_empty?

    ActiveRecord::Base.transaction do
      DemoLoader.call(time_zone:)
      Setting.current.update!(demo_loaded: true)
    end
    true
  end

  # Reset demo: wipes it and loads it again, dated from now.
  def reset!(time_zone:)
    ActiveRecord::Base.transaction do
      wipe!
      reset_settings!(demo_loaded: true)
      DemoLoader.call(time_zone:)
    end
  end

  # Set it up for real: wipes the demo and leaves demo mode. The checklist opens at the step the
  # owner left (Setting#open_setup_step).
  def leave!
    ActiveRecord::Base.transaction do
      wipe!
      reset_settings!(demo_loaded: false)
    end
  end

  def reset_settings!(demo_loaded:)
    setting = Setting.current
    setting.update!(Setting.column_defaults.except(*KEPT_SETTINGS).merge("demo_loaded" => demo_loaded))
  end

  # Every demo row, and the demo's Inbox; an Inbox with no mail read stays.
  def wipe!
    demo_inboxes = Inbox.with_mail_read.ids
    connection = ActiveRecord::Base.connection
    connection.disable_referential_integrity do
      (connection.tables - KEPT_TABLES).each { connection.execute("DELETE FROM #{connection.quote_table_name(_1)}") }
      Inbox.where(id: demo_inboxes).delete_all
    end
  end
end
