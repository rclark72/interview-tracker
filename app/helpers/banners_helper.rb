# The banners at the top of every page: what's left to set up, the first Backfill, a missing LLM
# key or Inbox password, and Inboxes whose login was refused. They read only statuses and whether
# secrets are saved, never the secrets, so they render even when the encryption keys are lost.
module BannersHelper
  def failing_inboxes
    Inbox.reported_failing.order(:address)
  end

  # Until setup finishes, unless the Demo is loaded, and not on the welcome and the checklist
  # (and its Setup:: steps), which are setup itself.
  def finish_setting_up_banner?
    Setting.current.setup_unfinished? && %w[welcomes setups setup].exclude?(controller_path.split("/").first)
  end

  # Once set up with no key for the model in use, Emails wait.
  def llm_key_missing?
    setting = Setting.current
    setting.setup_finished? && !setting.llm_key_saved?
  end

  # Once set up with no Inbox password left, as when every Inbox was removed: no mail is read.
  def inbox_password_missing?
    Setting.current.setup_finished? && !Inbox.with_password.exists?
  end
end
