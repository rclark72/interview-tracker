# What's next on the Opportunity page (release one spec, sections 10 and 12): the owner adds an Own
# Follow-up, closes an open one as Done or Not needed, or reopens a closed one. At a final Stage every
# Follow-up has closed, so nothing is added or reopened there. All of it stays in the tracker, so the
# Demo allows it.
class Opportunities::FollowUpsController < ApplicationController
  before_action :set_opportunity

  def create
    return refuse_at_final_stage if @opportunity.final?

    follow_up = @opportunity.follow_ups.add_by_hand!(what: params.require(:what), due_on: params[:due_on].presence)
    redirect_to @opportunity, notice: "Follow-up added: #{follow_up.what}."
  rescue ActionController::ParameterMissing, ActiveRecord::RecordInvalid
    redirect_to @opportunity, alert: "Say what the Follow-up is."
  end

  def update
    follow_up = @opportunity.follow_ups.find(params[:id])
    case params.require(:state)
    when "done" then follow_up.done!
    when "not_needed" then follow_up.not_needed!
    when "open"
      return refuse_at_final_stage if @opportunity.final?

      follow_up.reopen!
    else raise ActionController::BadRequest, "#{params[:state]} is not a Follow-up state"
    end
    redirect_to @opportunity, notice: "#{follow_up.what}: #{follow_up.state.humanize(capitalize: false)}."
  end

  private

  def set_opportunity
    @opportunity = Opportunity.find(params[:opportunity_id])
  end

  def refuse_at_final_stage
    redirect_to @opportunity, alert: "No open Follow-ups at a final Stage."
  end
end
