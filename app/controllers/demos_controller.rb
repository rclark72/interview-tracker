# The Demo (onboarding spec, section 8): Try it with demo data loads it on an empty tracker, in the
# browser's time zone; Reset demo loads it again with fresh dates; Set it up for real wipes it and
# opens the checklist at the step the owner left. Each of the last two has one confirm, in the
# demo banner.
class DemosController < ApplicationController
  skip_before_action :open_welcome_on_first_run

  def create
    if Demo.start!(time_zone:)
      redirect_to root_path, status: :see_other
    else
      redirect_to root_path, status: :see_other, alert: "The Demo only loads on an empty tracker."
    end
  end

  def reset
    Demo.reset!(time_zone:) if demo?
    redirect_to root_path, status: :see_other
  end

  def destroy
    Demo.leave! if demo?
    redirect_to setup_path, status: :see_other
  end

  private

  # The browser's zone, sent by Try it with demo data; else Settings', which Reset demo keeps.
  def time_zone
    zone = params[:time_zone].to_s
    ActiveSupport::TimeZone[zone] ? zone : Setting.current.time_zone
  end
end
