# The owner names the Company of an Opportunity whose Company is still unknown.
class Opportunities::CompaniesController < ApplicationController
  def update
    opportunity = Opportunity.find(params[:opportunity_id])
    company = opportunity.name_company_by_hand!(params[:value])
    redirect_to opportunity, notice: "Company set to #{company.name}."
  rescue ArgumentError, ActiveRecord::RecordInvalid => error
    redirect_to opportunity, alert: error.message
  end
end
