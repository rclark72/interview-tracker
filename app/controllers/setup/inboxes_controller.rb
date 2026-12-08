module Setup
  # The checklist's First Inbox step. A password typed is saved and tested at once
  # (InboxConnectionTest, as in Settings), and kept even if the test fails; a blank one keeps the
  # saved password.
  class InboxesController < SetupsController
    include InboxParams

    def create
      inbox = Inbox.new(new_inbox_params)
      save_and_test(inbox) { inbox.save }
    end

    def update
      inbox = Inbox.find(params[:id])
      save_and_test(inbox) { inbox.update(inbox_params(inbox)) }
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
