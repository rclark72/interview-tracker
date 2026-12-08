module Settings
  # Saves the Brandfetch client ID that Company profile logos are shown with, and tests it at once
  # by fetching a known logo. Blank removes it, and logos fall back to the Company's initials. A
  # client ID that fails its test is still saved.
  class BrandfetchesController < SettingsController
    def update
      setting = Setting.current
      if setting.update(brandfetch_client_id: params.dig(:setting, :brandfetch_client_id).to_s.strip.presence)
        notice = "Brandfetch client ID saved."
        return redirect_to(settings_path, status: :see_other, notice:) unless setting.brandfetch_client_id

        redirect_with_key_test(brandfetch_test(setting), form: "brandfetch", notice:)
      else
        render_settings(status: :unprocessable_content, setting:)
      end
    end

    # Test again, with the saved client ID.
    def test
      setting = Setting.current
      return redirect_to(settings_path, status: :see_other, alert: "Save a Brandfetch client ID first.") unless setting.brandfetch_client_id

      redirect_with_key_test(brandfetch_test(setting), form: "brandfetch")
    end

    private

    # The Referer is the one a browser showing logos here sends: Brandfetch blocks hotlinks without one.
    def brandfetch_test(setting) = BrandfetchTest.call(setting.brandfetch_client_id, referer: "#{request.base_url}/")
  end
end
