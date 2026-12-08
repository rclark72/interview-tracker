# Inbox addresses and app passwords, LLM keys and the model in use. Saved secrets are never
# shown again, only replaced.
class SettingsController < ApplicationController
  def show
    render_settings
  end

  private

  # Also used to show a form again with its errors.
  # inboxes: Inboxes with unsaved edits, by id. new_inbox: the Add an Inbox form's Inbox.
  def render_settings(status: :ok, inboxes: {}, new_inbox: nil, setting: nil)
    @inboxes = Inbox.order(:id).map { |inbox| inboxes[inbox.id] || inbox }
    @new_inbox = new_inbox || Inbox.new(provider: Inbox::PROVIDERS.keys.first)
    @setting = setting || Setting.current
    @key_test = KeyTestResult.from_flash(flash[:key_test])
    render "settings/show", status:
  end

  # Shows a key test's result below its form after the redirect.
  def redirect_with_key_test(result, **messages)
    redirect_to settings_path(anchor: result.for_form), status: :see_other, flash: { key_test: result.to_flash, **messages }
  end
end
