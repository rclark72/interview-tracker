# The banners at the top of every page: what's left to set up, Inboxes whose login was refused,
# and the LLM key in use when it is failing. They read only statuses and whether secrets are saved, never the secrets, so they
# render even when the encryption keys are lost.
module BannersHelper
  def failing_inboxes
    Inbox.reported_failing.order(:address)
  end

  # The Setting while the key in use is failing, or nil. Extraction is paused meanwhile
  # (Setting#extraction_paused?).
  def setting_with_failing_llm_key
    setting = Setting.current
    setting if setting.llm_key_failing?
  end

  # What still stops the tracker from working, as short phrases. Empty when set up.
  def setup_gaps
    setting = Setting.current
    gaps = []
    gaps << "add an Inbox app password" unless Inbox.with_password.exists?
    unless setting.llm_ready?
      gaps << "add the #{Setting::LLM_PROVIDERS.fetch(setting.llm_provider)} API key for #{Setting::LLM_MODELS.dig(setting.llm_model, :name)}"
    end
    gaps
  end
end
