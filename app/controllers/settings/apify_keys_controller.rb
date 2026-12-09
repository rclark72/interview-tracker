module Settings
  # Saves the Apify key that Contact profiles are looked up with (docs/contact-profiles-spec.md
  # section 3), and tests it at once with Apify's free calls (ApifyKey#test!). A key that fails its
  # test is still saved, and marked failing. A blank save keeps the saved key; Remove deletes it.
  class ApifyKeysController < SettingsController
    def update
      key = params.dig(:setting, :apify_api_key).to_s.strip.presence
      return redirect_to(settings_path(anchor: "apify"), status: :see_other) unless key

      setting = Setting.current
      setting.update!(apify_api_key: key)
      redirect_with_key_test(ApifyKey.new(setting).test!, form: "apify", notice: "Apify key saved.")
    end

    # Test again, with the saved key.
    def test
      setting = Setting.current
      return redirect_to(settings_path, status: :see_other, alert: "Save an Apify key first.") unless ApifyKey.saved?(setting)

      redirect_with_key_test(ApifyKey.new(setting).test!, form: "apify")
    end

    def destroy
      Setting.current.update!(apify_api_key: nil, apify_key_failure: nil)
      redirect_to settings_path(anchor: "apify"), status: :see_other, notice: "Apify key removed."
    end
  end
end
