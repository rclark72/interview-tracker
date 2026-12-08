# The owner's free-text Prep notes. Only the owner writes them, so they are never locked.
class Opportunities::PrepNotesController < ApplicationController
  def update
    opportunity = Opportunity.find(params[:opportunity_id])
    opportunity.update!(prep_notes: params[:prep_notes].presence)
    redirect_to opportunity, notice: "Prep notes saved."
  end
end
