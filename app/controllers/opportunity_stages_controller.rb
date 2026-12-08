# A hand Stage change, made by dragging a card on the board.
class OpportunityStagesController < ApplicationController
  def update
    opportunity = Opportunity.unmerged.find(params[:opportunity_id])
    stage = params.require(:stage)

    if Stage::ALL.include?(stage)
      opportunity.change_stage_by_hand!(stage)
      redirect_to root_path, status: :see_other
    else
      head :unprocessable_content
    end
  end
end
