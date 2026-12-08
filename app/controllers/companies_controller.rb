# The owner's notes on a Company, and its name, edited from the Company panel of an Opportunity.
class CompaniesController < ApplicationController
  def update
    company = Company.find(params[:id])
    if params.key?(:value)
      company.rename_by_hand!(params[:value])
      redirect_back_or_to root_path, notice: "Company renamed to #{company.name}."
    else
      company.update!(notes: params[:notes].presence)
      redirect_back_or_to root_path, notice: "Company notes saved."
    end
  rescue ActiveRecord::RecordInvalid => error
    redirect_back_or_to root_path, alert: error.record.errors.full_messages.to_sentence
  end
end
