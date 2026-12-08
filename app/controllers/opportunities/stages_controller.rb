# A hand Stage change, made by dragging a card on the Home board or from the Opportunity page.
class Opportunities::StagesController < ApplicationController
  def update
    opportunity = Opportunity.find(params[:opportunity_id])
    opportunity.change_stage_by_hand!(params.require(:stage))
    redirect_back_or_to root_path, notice: "#{opportunity.display_name} moved to #{opportunity.stage.humanize}."
  rescue Opportunity::StageNotAllowed => error
    redirect_back_or_to root_path, alert: error.message
  end
end
