class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  # Every page shows dates and times in the zone chosen in Settings, and "today" is today there.
  around_action :use_display_time_zone

  private

  def use_display_time_zone(&)
    Time.use_zone(Setting.current.display_time_zone, &)
  end
end
