module Settings
  # Saves the time zone every page shows dates and times in.
  class TimeZonesController < SettingsController
    def update
      setting = Setting.current
      if setting.update(params.fetch(:setting, {}).permit(:time_zone))
        redirect_to settings_path, status: :see_other, notice: "Time zone saved."
      else
        render_settings(status: :unprocessable_content, setting:)
      end
    end
  end
end
