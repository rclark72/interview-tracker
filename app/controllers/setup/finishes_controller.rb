module Setup
  # Finish on the setup checklist (onboarding spec, section 6). Start reading my mail marks setup
  # finished and starts the Backfill, given a connected Inbox. Finish later, in the checklist's
  # header and the blocked Finish, opens the tracker with the Finish setting up banner.
  class FinishesController < SetupsController
    def create
      setting = Setting.current
      unless Inbox.finishing
        setting.open_setup_step!("finish")
        return redirect_to(setup_path(anchor: "setup-finish"), status: :see_other)
      end

      setting.finish_setup!
      redirect_to root_path, status: :see_other
    end

    def later
      Setting.current.finish_setup_later!
      redirect_to root_path, status: :see_other
    end
  end
end
