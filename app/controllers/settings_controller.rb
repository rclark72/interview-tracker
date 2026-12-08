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
    render "settings/show", status:
  end
end
