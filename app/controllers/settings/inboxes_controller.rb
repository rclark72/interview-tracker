module Settings
  # Saves an Inbox's address and app password, and tests its connection. A blank password field
  # keeps the saved password.
  class InboxesController < SettingsController
    before_action :set_inbox

    def update
      if @inbox.update(inbox_params)
        redirect_to settings_path, status: :see_other, notice: "#{@inbox.provider_name} saved."
      else
        render_settings(status: :unprocessable_content, inboxes: { @inbox.provider => @inbox })
      end
    end

    # The form's other button: saves whatever was typed, then tries it.
    def test
      return render_settings(status: :unprocessable_content, inboxes: { @inbox.provider => @inbox }) unless @inbox.update(inbox_params)
      return redirect_to(settings_path, status: :see_other, alert: "Save an app password for #{@inbox.provider_name} first.") unless @inbox.password_saved?

      result = InboxConnectionTest.call(@inbox)
      redirect_to settings_path, status: :see_other, flash: { (result.ok? ? :notice : :alert) => result.message }
    end

    private

    def set_inbox
      provider = params[:provider]
      raise ActionController::RoutingError, "No such provider" unless Inbox::PROVIDERS.key?(provider)

      @inbox = Inbox.for_provider(provider)
    end

    def inbox_params
      params.fetch(:inbox, {}).permit(:address, :app_password).compact_blank
    end
  end
end
