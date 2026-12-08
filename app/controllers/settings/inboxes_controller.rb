module Settings
  # Adds, saves, tests, pauses, resumes and removes Inboxes. A blank password field keeps the saved
  # password. The provider is chosen when an Inbox is added and never changes.
  class InboxesController < SettingsController
    SERVER_FIELDS = %i[host port security login sent_mailbox].freeze

    before_action :set_inbox, except: :create

    def create
      @inbox = Inbox.new(params.fetch(:inbox, {}).permit(:provider, *SERVER_FIELDS, :address, :app_password).compact_blank)
      if @inbox.save
        redirect_to settings_path(anchor: inbox_anchor(@inbox)), status: :see_other, notice: "#{@inbox.address} added."
      else
        render_settings(status: :unprocessable_content, new_inbox: @inbox)
      end
    end

    def update
      if @inbox.update(inbox_params)
        redirect_to settings_path(anchor: inbox_anchor(@inbox)), status: :see_other, notice: "#{@inbox.address} saved."
      else
        render_settings(status: :unprocessable_content, inboxes: { @inbox.id => @inbox })
      end
    end

    # The form's other button: saves whatever was typed, then tries it.
    def test
      return render_settings(status: :unprocessable_content, inboxes: { @inbox.id => @inbox }) unless @inbox.update(inbox_params)
      return redirect_to(settings_path, status: :see_other, alert: "Save an app password for #{@inbox.address} first.") unless @inbox.password_saved?

      result = InboxConnectionTest.call(@inbox)
      redirect_to settings_path(anchor: inbox_anchor(@inbox)), status: :see_other, flash: { (result.ok? ? :notice : :alert) => result.message }
    end

    def pause
      @inbox.pause!
      redirect_to settings_path(anchor: inbox_anchor(@inbox)), status: :see_other,
                                notice: "#{@inbox.address} paused. Its mail stays; no new mail is read."
    end

    def resume
      @inbox.resume!
      redirect_to settings_path(anchor: inbox_anchor(@inbox)), status: :see_other,
                                notice: "#{@inbox.address} resumed. The next sync catches up on up to 2 months of mail."
    end

    def destroy
      if @inbox.removable? && @inbox.destroy
        redirect_to settings_path, status: :see_other, notice: "#{@inbox.address} removed."
      else
        redirect_to settings_path(anchor: inbox_anchor(@inbox)), status: :see_other,
                                  alert: "#{@inbox.address} has mail read from it, so it can only be paused."
      end
    end

    private

    def set_inbox
      @inbox = Inbox.find(params[:id])
    end

    # Only Other IMAP server has its own server settings. A blank password keeps the saved one;
    # a blank login or Sent folder goes back to the default.
    def inbox_params
      fields = @inbox.other? ? [ *SERVER_FIELDS, :address, :app_password ] : %i[address app_password]
      permitted = params.fetch(:inbox, {}).permit(*fields)
      permitted.delete(:app_password) if permitted[:app_password].blank?
      permitted.delete(:address) if permitted[:address].blank?
      permitted
    end

    def inbox_anchor(inbox) = "inbox-#{inbox.id}"
  end
end
