module Setup
  # The checklist's First Inbox step. A password typed is saved and tested at once
  # (InboxConnectionTest, as in Settings), and kept even if the test fails; a blank one keeps the
  # saved password.
  class InboxesController < SetupsController
    SERVER_FIELDS = Settings::InboxesController::SERVER_FIELDS

    def create
      inbox = Inbox.new(params.fetch(:inbox, {}).permit(:provider, *SERVER_FIELDS, :address, :app_password).compact_blank)
      save_and_test(inbox) { inbox.save }
    end

    def update
      inbox = Inbox.find(params[:id])
      fields = inbox.other? ? [ *SERVER_FIELDS, :address, :app_password ] : %i[address app_password]
      save_and_test(inbox) { inbox.update(params.fetch(:inbox, {}).permit(*fields).compact_blank) }
    end

    # Test again, with the saved password.
    def test
      inbox = Inbox.find(params[:id])
      return redirect_to(setup_path, status: :see_other, alert: "Save an app password first.") unless inbox.password_saved?

      redirect_with_key_test(InboxConnectionTest.call(inbox), step: "inbox")
    end

    private

    def save_and_test(inbox)
      return render_setup(status: :unprocessable_content, inbox:) unless yield
      return redirect_to(setup_path(anchor: "setup-inbox"), status: :see_other) unless inbox.saved_change_to_app_password? && inbox.password_saved?

      redirect_with_key_test(InboxConnectionTest.call(inbox), step: "inbox")
    end
  end
end
