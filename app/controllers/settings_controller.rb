# Inbox addresses and app passwords, LLM keys and the model in use. Saved secrets are never
# shown again, only replaced.
class SettingsController < ApplicationController
  # The owner can always reach Settings, even before setup.
  skip_before_action :open_welcome_on_first_run
  helper_method :inbox_anchor

  def show
    render_settings
  end

  private

  # Also used to show a form again with its errors.
  # inboxes: Inboxes with unsaved edits, by id. new_inbox: the Add an Inbox form's Inbox.
  def render_settings(status: :ok, inboxes: {}, new_inbox: nil, setting: nil)
    @inboxes = Inbox.shown.order(:id).map { |inbox| inboxes[inbox.id] || inbox }
    @new_inbox = new_inbox || Inbox.new(provider: Inbox::PROVIDERS.keys.first)
    @setting = setting || Setting.current
    @key_test = KeyTestResult.from_flash(flash[:key_test])
    @key_test_form = flash[:key_test_form]
    render "settings/show", status:
  end

  # Shows a key test's result below the form whose id is form, after the redirect.
  def redirect_with_key_test(result, form:, **messages)
    redirect_to settings_path(anchor: form), status: :see_other,
                                             flash: { key_test: result.to_flash, key_test_form: form, **messages }
  end

  def inbox_anchor(inbox) = "inbox-#{inbox.id}"
end
