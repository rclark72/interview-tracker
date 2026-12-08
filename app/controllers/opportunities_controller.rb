class OpportunitiesController < ApplicationController
  def show
    @opportunity = Opportunity.find(params[:id])
    # A merged-away Opportunity lives on in the one it went into.
    redirect_to @opportunity.kept_opportunity if @opportunity.merged_into_id
  end
end
