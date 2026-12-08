# Inbox addresses and app passwords, LLM keys and the model in use. Saved secrets are never
# shown again, only replaced.
class SettingsController < ApplicationController
  def show
    render_settings
  end

  private

  # Also used to show a form again with its errors.
  def render_settings(status: :ok, inboxes: {}, setting: nil)
    @inboxes = Inbox::PROVIDERS.keys.map { |provider| inboxes[provider] || Inbox.for_provider(provider) }
    @setting = setting || Setting.current
    render "settings/show", status:
  end
end
