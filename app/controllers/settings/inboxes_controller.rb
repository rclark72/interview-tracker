module Settings
  # Adds, saves, tests, pauses, resumes and removes Inboxes. A blank password field keeps the saved
  # password; a new one is tested at once, and kept even if the test fails. The provider is chosen
  # when an Inbox is added and never changes.
  class InboxesController < SettingsController
    include InboxParams

    not_available_in_demo :add_inbox, only: :create
    not_available_in_demo :test_connection, only: :test
    before_action :set_inbox, except: :create

    def create
      @inbox = Inbox.new(new_inbox_params)
      if @inbox.save
        redirect_after_save(notice: "#{@inbox.address} added.")
      else
        render_settings(status: :unprocessable_content, new_inbox: @inbox)
      end
    end

    def update
      if @inbox.update(inbox_params(@inbox))
        redirect_after_save(notice: "#{@inbox.address} saved.")
      else
        render_settings(status: :unprocessable_content, inboxes: { @inbox.id => @inbox })
      end
    end

    # The form's other button: saves whatever was typed, then tries it.
    def test
      return render_settings(status: :unprocessable_content, inboxes: { @inbox.id => @inbox }) unless @inbox.update(inbox_params(@inbox))
      return redirect_to(settings_path, status: :see_other, alert: "Save an app password for #{@inbox.address} first.") unless @inbox.password_saved?

      redirect_with_key_test(InboxConnectionTest.call(@inbox), form: inbox_anchor(@inbox))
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

    # Tests a newly saved password straight away, and shows its result with the notice. Not in the
    # Demo, which never reaches a mail server.
    def redirect_after_save(notice:)
      if @inbox.saved_change_to_app_password? && @inbox.password_saved? && Demo.allows?(:test_connection)
        return redirect_with_key_test(InboxConnectionTest.call(@inbox), form: inbox_anchor(@inbox), notice:)
      end

      redirect_to settings_path(anchor: inbox_anchor(@inbox)), status: :see_other, notice:
    end

    def set_inbox
      @inbox = Inbox.find(params[:id])
    end
  end
end
