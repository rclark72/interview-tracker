# The setup checklist (onboarding spec, section 4): every step on one page, done and skipped ones
# folded, the step the owner is on open.
class SetupsController < ApplicationController
  skip_before_action :open_welcome_on_first_run

  def show
    @setting = Setting.current
  end

  # Opens another step: Back, Change and Set up.
  def update
    step = params[:step].to_s
    return head(:not_found) unless Setting::SETUP_STEPS.key?(step)

    Setting.current.open_setup_step!(step)
    redirect_to setup_path, status: :see_other
  end
end
