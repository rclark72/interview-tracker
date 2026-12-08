# "Not a job" on the Opportunity page: removes an Opportunity that was never a real one, such as
# an email verification the LLM read as outreach.
class Opportunities::RemovalsController < ApplicationController
  def create
    opportunity = Opportunity.find(params[:opportunity_id])
    opportunity.remove_as_not_a_job!
    redirect_to root_path, notice: "Removed #{opportunity.display_name}: not a job opportunity."
  end
end
