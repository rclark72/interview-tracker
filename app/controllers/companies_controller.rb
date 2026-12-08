# The owner's notes on a Company, edited from the Company panel of an Opportunity.
class CompaniesController < ApplicationController
  def update
    company = Company.find(params[:id])
    company.update!(notes: params[:notes].presence)
    redirect_back_or_to root_path, notice: "Company notes saved."
  end
end
