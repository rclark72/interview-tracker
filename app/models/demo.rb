# The Demo (Glossary: Demo; onboarding spec, section 8): its lifecycle, and what never runs while
# it does.
#
# "Try it with demo data" and `bin/rails db:seed` start it on an empty tracker: Settings is marked
# as demo, the owner's time zone is put aside for the browser's, and DemoLoader loads the made-up
# job search. Reset demo loads it again with fresh dates; Set it up for real wipes it, leaves the
# Demo and gives back the owner's time zone. Both ways out keep what the owner saved for real: the
# LLM keys (with the model in use and what their tests found), the Brandfetch client ID, the Apify
# key, an Inbox with no mail read and how far setup got, so the checklist opens where they left it.
# The rest of Settings goes back to its defaults.
#
# The Demo is only ever loaded on an empty tracker, so every row but Settings and an Inbox with no
# mail read (one left from an unfinished setup) is demo data, and wiping it empties every table.
module Demo
  # What never runs while the Demo runs: what would reach the owner's real mail, reading mail
  # (Sync), extracting Emails, Send on, an Inbox's Test connection, adding an Inbox and Look up
  # again; looking anyone up on LinkedIn, which would spend the owner's real Apify key over the
  # network (ADR 0003); and looking a Contact up on the web or writing their Interviewer briefs,
  # whose demo profiles and briefs are invented (contact profiles spec, section 11). Pages show
  # "Not available in demo" in place of each button (ApplicationHelper#outside_demo), controllers
  # refuse them (ApplicationController.not_available_in_demo), and the jobs check allows?.
  # Everything else runs: Company profile lookups and the LLM, Brandfetch and Apify key tests do
  # once their key is saved, as Settings stays open in the Demo.
  NOT_AVAILABLE = %i[sync extraction send_on test_connection add_inbox look_up_again look_up_on_linkedin
                     look_up_on_the_web write_briefs].freeze

  # Kept by wiping: Settings, which is reset column by column (KEPT_SETTINGS), and Inboxes, of
  # which only the demo's own goes.
  KEPT_TABLES = %w[settings inboxes schema_migrations ar_internal_metadata].freeze

  module_function

  def running?(setting = Setting.current) = setting.demo_loaded?

  # Whether action (NOT_AVAILABLE) may run now: not while the Demo runs.
  def allows?(action, setting = Setting.current)
    raise ArgumentError, "#{action} is not something the Demo stops" unless NOT_AVAILABLE.include?(action)

    !running?(setting)
  end

  # What the owner saved for real, kept through Reset demo and Set it up for real: the LLM keys,
  # with the model in use and what their tests found, the Brandfetch client ID, the Apify key,
  # whether it is failing and whether its first search of everyone is still due, and how far setup
  # got, so the checklist opens where they left it.
  def kept_settings
    [ *Setting::KEY_COLUMNS.values, *LlmKey.status_columns, :llm_model, :brandfetch_client_id,
      :apify_api_key, *ApifyKey.status_columns, :apify_search_everyone_due, :setup_steps, :setup_step, :setup_finish_later_at, :time_zone_before_demo, :id, :created_at, :updated_at ].map(&:to_s)
  end

  # Try it with demo data is offered only on an empty tracker before setup finishes. Leaving wipes
  # every row but Settings and an Inbox with no mail read, so it is offered only when there are
  # none: no Opportunities, no Inbox with mail read (Setting.tracker_empty?), and nothing else the
  # owner saved, such as a Company.
  def offered?
    setting = Setting.current
    return false if running?(setting) || setting.setup_finished? || !Setting.tracker_empty?

    connection = ActiveRecord::Base.connection
    (connection.tables - KEPT_TABLES).none? { connection.select_value("SELECT 1 FROM #{connection.quote_table_name(_1)} LIMIT 1") }
  end

  # Loads the Demo in the browser's time zone, only when it is offered. False, with nothing loaded,
  # otherwise.
  def start!(time_zone:, loader: DemoLoader)
    return false unless offered?

    setting = Setting.current
    ActiveRecord::Base.transaction do
      setting.update!(demo_loaded: true, time_zone_before_demo: setting.time_zone, time_zone: named_zone(time_zone))
      loader.call(time_zone:)
    end
    true
  end

  # Reset demo: wipes it and loads it again, dated from now.
  def reset!(time_zone:, loader: DemoLoader)
    ActiveRecord::Base.transaction do
      wipe!
      reset_settings!("demo_loaded" => true, "time_zone" => named_zone(time_zone))
      loader.call(time_zone:)
    end
  end

  # Set it up for real: wipes the demo, leaves the Demo and gives back the owner's time zone. The
  # checklist opens at the step the owner left (Setting#open_setup_step).
  def leave!
    ActiveRecord::Base.transaction do
      wipe!
      before = Setting.current.time_zone_before_demo
      reset_settings!("demo_loaded" => false, "time_zone" => before || Setting.column_defaults["time_zone"],
                      "time_zone_before_demo" => nil)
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

  # Everything in Settings but what the owner saved for real goes back to its default.
  def reset_settings!(changes)
    Setting.current.update!(Setting.column_defaults.except(*kept_settings).merge(changes))
  end

  # The browser gives a zone such as America/Chicago; Settings keeps one of Rails' names. Rails
  # names only some zones, so one it doesn't (America/Boise) gets a named zone whose clock reads
  # the same all year (Mountain Time), else one that reads the same now.
  def named_zone(time_zone, now: Time.current)
    zone = ActiveSupport::TimeZone[time_zone] or raise ArgumentError, "#{time_zone} is not a known time zone"
    named = ActiveSupport::TimeZone.all
    year = (0..11).map { now.beginning_of_year + _1.months + 14.days }
    named.find { _1 == zone }&.name ||
      named.find { _1.tzinfo.name == zone.tzinfo.name }&.name ||
      named.find { |other| year.all? { _1.in_time_zone(other).utc_offset == _1.in_time_zone(zone).utc_offset } }&.name ||
      named.find { now.in_time_zone(_1).utc_offset == now.in_time_zone(zone).utc_offset }.name
  end
  private_class_method :wipe!, :reset_settings!, :kept_settings
end
