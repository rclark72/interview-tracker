module Settings
  # Saves the LLM API keys and the model in use. A blank key field keeps the saved key. Each key
  # typed is tested straight away (LlmKeyTest), and kept even when its test fails. Each test's
  # result sets that key's status (Setting#llm_key_tested!).
  class LlmsController < SettingsController
    def update
      save_and_test
    end

    # A saved key's Test again button: saves whatever was typed, then tests that provider's key.
    def test
      provider = params[:provider].to_s
      return head(:not_found) unless Setting::LLM_PROVIDERS.key?(provider)

      save_and_test(provider)
    end

    private

    # Tests each key typed, plus retest's saved key. The results go through flash as plain hashes;
    # LlmKeyTestsHelper#llm_key_test_results reads them back.
    def save_and_test(retest = nil)
      setting = Setting.current
      return render_settings(status: :unprocessable_content, setting:) unless setting.update(llm_params)

      tested = typed_providers | [ retest ].compact.select { setting.llm_key_saved?(_1) }
      results = tested.map { LlmKeyTest.call(_1).tap { |result| setting.llm_key_tested!(result) }.to_h }
      redirect_to settings_path(anchor: "llm"), status: :see_other,
                  notice: "LLM settings saved.", flash: { llm_key_tests: results.presence }.compact
    end

    def llm_params
      params.fetch(:setting, {}).permit(:llm_model, *Setting::KEY_COLUMNS.values).compact_blank
    end

    def typed_providers
      Setting::KEY_COLUMNS.filter_map { |provider, column| provider if llm_params.key?(column) }
    end
  end
end
