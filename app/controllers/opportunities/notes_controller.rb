# The owner's free-text Notes on an Opportunity. Only the owner writes them, so they are never locked.
class Opportunities::NotesController < ApplicationController
  def update
    opportunity = Opportunity.find(params[:opportunity_id])
    opportunity.update!(notes: params[:notes].presence)
    redirect_to opportunity, notice: "Notes saved."
  end
end
