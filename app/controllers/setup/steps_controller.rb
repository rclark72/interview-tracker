module Setup
  # Continue and Skip for now on the setup checklist. Continue saves the time zone on its step,
  # and on the LLM key, First Inbox and Company logos steps needs something saved first; a saved
  # key that failed its test still counts. Only the LLM key and Company logos can be skipped.
  class StepsController < ApplicationController
    skip_before_action :open_welcome_on_first_run
    before_action :set_step

    NOTHING_SAVED = {
      "llm" => "Save and test a key first, or Skip for now.",
      "inbox" => "Save and test an Inbox first.",
      "logos" => "Save and test a client ID first, or Skip for now."
    }.freeze

    def continue
      setting = Setting.current
      if @step == "time_zone" && !setting.update(params.fetch(:setting, {}).permit(:time_zone))
        return redirect_to(setup_path, status: :see_other, alert: setting.errors.full_messages.to_sentence)
      end
      return redirect_to(setup_path, status: :see_other, alert: NOTHING_SAVED[@step]) unless saved?(setting)

      setting.complete_setup_step!(@step, "done")
      redirect_to setup_path, status: :see_other
    end

    def skip
      return head(:not_found) unless Setting::SKIPPABLE_SETUP_STEPS.include?(@step)

      Setting.current.complete_setup_step!(@step, "skipped")
      redirect_to setup_path, status: :see_other
    end

    private

    # Finish has its own button (#123), not Continue.
    def set_step
      @step = params[:id].to_s
      head(:not_found) unless Setting::SETUP_STEPS.key?(@step) && @step != "finish"
    end

    def saved?(setting)
      case @step
      when "llm" then setting.llm_key_saved?
      when "inbox" then Inbox.with_password.exists?
      when "logos" then setting.brandfetch_client_id.present?
      else true
      end
    end
  end
end
