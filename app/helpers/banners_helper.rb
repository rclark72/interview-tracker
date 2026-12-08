# The banners at the top of every page: what's left to set up, the first Backfill, a missing LLM
# key, and Inboxes whose login was refused. They read only statuses and whether secrets are saved,
# never the secrets, so they render even when the encryption keys are lost.
module BannersHelper
  def failing_inboxes
    Inbox.reported_failing.order(:address)
  end

  # The Setting while setup is unfinished, for the Finish setting up banner; nil once set up or
  # with the Demo loaded, and on the welcome and the checklist, which are setup itself.
  def setting_with_setup_left
    setting = Setting.current
    setting if setting.setup_unfinished? && !controller.is_a?(SetupsController) && !controller.is_a?(WelcomesController)
  end

  # Once set up with no key for the model in use, Emails wait (Setting#llm_ready?).
  def llm_key_missing?
    setting = Setting.current
    setting.setup_finished? && !setting.llm_key_saved?
  end
end
