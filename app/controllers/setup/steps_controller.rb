module Setup
  # Continue and Skip for now on the setup checklist. Continue saves the time zone on its step.
  # Only the LLM key and Company logos can be skipped.
  class StepsController < SetupsController
    before_action :set_step

    def continue
      setting = Setting.current
      if @step == "time_zone" && !setting.update(params.fetch(:setting, {}).permit(:time_zone))
        return redirect_to(setup_path, status: :see_other, alert: setting.errors.full_messages.to_sentence)
      end

      setting.complete_setup_step!(@step, "done")
      redirect_to setup_path, status: :see_other
    end

    def skip
      return head(:not_found) unless Setting::SKIPPABLE_SETUP_STEPS.include?(@step)

      Setting.current.complete_setup_step!(@step, "skipped")
      redirect_to setup_path, status: :see_other
    end

    private

    def set_step
      @step = params[:id].to_s
      head(:not_found) unless Setting::CONTINUABLE_SETUP_STEPS.include?(@step)
    end
  end
end
