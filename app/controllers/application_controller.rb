class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  # Every page shows dates and times in the zone chosen in Settings, and "today" is today there.
  around_action :use_display_time_zone

  # A newcomer on an empty tracker starts at the welcome (onboarding spec, section 3). Settings and
  # the setup pages themselves skip this.
  before_action :open_welcome_on_first_run

  helper_method :demo?, :demo_offered?

  # Refuses action, one of Demo::NOT_AVAILABLE, while the Demo runs (onboarding spec, section 8),
  # as a before_action for the controller actions that would do it.
  def self.not_available_in_demo(action, **)
    before_action(**) do
      redirect_back_or_to root_path, status: :see_other, alert: "Not available in demo" unless Demo.allows?(action)
    end
  end

  private

  def demo? = Demo.running?

  # Try it with demo data: only on an empty tracker before setup finishes (Demo.offered?).
  def demo_offered? = Demo.offered?

  # The welcome and the checklist, while the Demo runs: setting up for real starts from the demo
  # banner, which wipes the Demo first. Use as a before_action.
  def open_tracker_in_demo
    redirect_to root_path if demo?
  end

  def open_welcome_on_first_run
    redirect_to welcome_path if request.get? && Setting.current.first_run?
  end

  # The notice once a LinkedIn lookup or search is asked for (record, a LinkedinProfile or
  # LinkedinSearch): while the Apify key is failing it waits to `waiting` on LinkedIn (contact
  # profiles spec, section 9); otherwise it is notice.
  def linkedin_notice(record, waiting:, notice:)
    record.waiting_for_key? ? "Waiting for your Apify key to #{waiting} on LinkedIn." : notice
  end

  def use_display_time_zone(&)
    Time.use_zone(Setting.current.display_time_zone, &)
  end
end
