module Settings
  # Saves the LLM API keys and the model in use. A blank key field keeps the saved key. Each key
  # typed is tested straight away (LlmKeyTest), and kept even when its test fails.
  class LlmsController < SettingsController
    def update
      save_and_test
    end

    # A saved key's Test button: saves whatever was typed, then tests that provider's key.
    def test
      provider = params[:provider].to_s
      return head(:not_found) unless Setting::LLM_PROVIDERS.key?(provider)

      save_and_test(provider)
    end

    private

    def save_and_test(also = nil)
      setting = Setting.current
      return render_settings(status: :unprocessable_content, setting:) unless setting.update(llm_params)

      tested = typed_providers | [ also ].compact.select { setting.llm_key_saved?(_1) }
      results = tested.to_h { |provider| [ provider, LlmKeyTest.call(provider).to_h.slice(:outcome, :reason) ] }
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
