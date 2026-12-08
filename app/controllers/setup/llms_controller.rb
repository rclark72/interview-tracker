module Setup
  # The checklist's LLM key step. Choosing a provider puts its model in use. A key typed is saved
  # and tested at once (LlmKeyTest, as in Settings), and kept even when its test fails.
  class LlmsController < SetupsController
    def update
      setting = Setting.current
      provider = params[:provider].presence || setting.llm_provider
      return head(:not_found) unless Setting::LLM_PROVIDERS.key?(provider)

      key = params[:key].to_s.strip.presence
      setting.update!({ llm_model: Setting.setup_model_for(provider) }.merge(key ? { Setting::KEY_COLUMNS.fetch(provider) => key } : {}))
      key ? redirect_with_test(setting) : redirect_to(setup_path(anchor: "setup-llm"), status: :see_other)
    end

    # Test again, with the saved key of the provider in use.
    def test
      setting = Setting.current
      return redirect_to(setup_path, status: :see_other, alert: "Save a key first.") unless setting.llm_key_saved?

      redirect_with_test(setting)
    end

    private

    # The result goes through flash as a plain hash, as in Settings (LlmKeyTestsHelper).
    def redirect_with_test(setting)
      redirect_to setup_path(anchor: "setup-llm"), status: :see_other,
                                                   flash: { llm_key_tests: [ LlmKeyTest.call(setting.llm_provider).to_h ] }
    end
  end
end
