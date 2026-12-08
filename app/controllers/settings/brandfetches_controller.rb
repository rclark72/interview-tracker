module Settings
  # Saves the Brandfetch client ID that Company profile logos are shown with. Blank removes it,
  # and logos fall back to the Company's initials.
  class BrandfetchesController < SettingsController
    def update
      setting = Setting.current
      if setting.update(brandfetch_client_id: params.dig(:setting, :brandfetch_client_id).to_s.strip.presence)
        redirect_to settings_path, status: :see_other, notice: "Brandfetch client ID saved."
      else
        render_settings(status: :unprocessable_content, setting:)
      end
    end
  end
end
