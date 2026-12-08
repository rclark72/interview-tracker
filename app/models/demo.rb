# Running and leaving the Demo (onboarding spec, section 8). "Try it with demo data" loads it on an
# empty tracker and marks Settings as demo; Reset demo loads it again with fresh dates; Set it up
# for real wipes it and leaves the Demo. Both ways out keep what the owner saved for real: the LLM
# keys (with the model in use and what their tests found), the Brandfetch client ID, an Inbox with
# no mail read and how far setup got, so the checklist opens where they left it. The rest of
# Settings goes back to its defaults, and Set it up for real gives back the time zone the owner
# had before the Demo put in the browser's (Setting::DemoState).
#
# The Demo is only ever loaded on an empty tracker, so every row but Settings and an Inbox with no
# mail read (one left from an unfinished setup) is demo data, and wiping it empties every table.
module Demo
  # Kept by wiping: Settings, which Setting::DemoState resets itself, and Inboxes, of which only
  # the demo's own goes.
  KEPT_TABLES = %w[settings inboxes schema_migrations ar_internal_metadata].freeze

  module_function

  # Try it with demo data is offered only on an empty tracker before setup finishes. Leaving wipes
  # every row but Settings and an Inbox with no mail read, so it is offered only when there are
  # none: no Opportunities, no Inbox with mail read (Setting.tracker_empty?), and nothing else the
  # owner saved, such as a Company.
  def offered?
    setting = Setting.current
    return false if setting.demo_loaded? || setting.setup_finished? || !Setting.tracker_empty?

    connection = ActiveRecord::Base.connection
    (connection.tables - KEPT_TABLES).none? { connection.select_value("SELECT 1 FROM #{connection.quote_table_name(_1)} LIMIT 1") }
  end

  # Loads the Demo in the browser's time zone, only when it is offered. False, with nothing loaded,
  # otherwise.
  def start!(time_zone:)
    return false unless offered?

    setting = Setting.current

    ActiveRecord::Base.transaction do
      setting.demo_loaded!
      DemoLoader.call(time_zone:)
    end
    true
  end

  # Reset demo: wipes it and loads it again, dated from now.
  def reset!(time_zone:)
    ActiveRecord::Base.transaction do
      wipe!
      Setting.current.demo_reset!
      DemoLoader.call(time_zone:)
    end
  end

  # Set it up for real: wipes the demo and leaves the Demo. The checklist opens at the step the
  # owner left (Setting#open_setup_step).
  def leave!
    ActiveRecord::Base.transaction do
      wipe!
      Setting.current.demo_left!
    end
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
  private_class_method :wipe!
end
