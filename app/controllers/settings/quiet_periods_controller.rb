module Settings
  # Saves the Quiet period of each Stage past Prospect, in days.
  class QuietPeriodsController < SettingsController
    def update
      setting = Setting.current
      if setting.update(quiet_period_params)
        redirect_to settings_path, status: :see_other, notice: "Quiet periods saved."
      else
        render_settings(status: :unprocessable_content, setting:)
      end
    end

    private

    def quiet_period_params
      params.fetch(:setting, {}).permit(*Setting::QUIET_DAYS_COLUMNS.values)
    end
  end
end
