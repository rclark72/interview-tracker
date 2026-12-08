module Settings
  # Saves the LLM API keys and the model in use. A blank key field keeps the saved key.
  class LlmsController < SettingsController
    def update
      setting = Setting.current
      if setting.update(llm_params)
        redirect_to settings_path, status: :see_other, notice: "LLM settings saved."
      else
        render_settings(status: :unprocessable_content, setting:)
      end
    end

    private

    def llm_params
      params.fetch(:setting, {}).permit(:llm_model, *Setting::KEY_COLUMNS.values).compact_blank
    end
  end
end
