module Setup
  # The checklist's LLM key step. A key typed is saved and tested at once
  # (LlmKeyTest, as in Settings), and kept even when its test fails. As in Settings, the result sets
  # the key's status (LlmKey#test!).
  class LlmsController < SetupsController
    def update
      setting = Setting.current
      key = params[:key].to_s.strip.presence
      setting[Setting::KEY_COLUMNS.fetch(setting.llm_provider)] = key if key
      setting.save!
      key ? redirect_with_test(setting) : redirect_to(setup_path(anchor: "setup-llm"), status: :see_other)
    end

    # Test again, with the saved key of the provider in use.
    def test
      setting = Setting.current
      return redirect_to(setup_path, status: :see_other, alert: "Save a key first.") unless LlmKey.in_use(setting).saved?

      redirect_with_test(setting)
    end

    private

    # The result goes through flash as a plain hash, as in Settings (LlmKeyTestsHelper).
    def redirect_with_test(setting)
      redirect_to setup_path(anchor: "setup-llm"), status: :see_other,
                                                   flash: { llm_key_tests: [ LlmKey.in_use(setting).test!.to_h ] }
    end
  end
end
