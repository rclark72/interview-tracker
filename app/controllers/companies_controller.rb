# A Company's name, edited from the Company panel of an Opportunity.
class CompaniesController < ApplicationController
  def update
    company = Company.find(params[:id])
    company.rename_by_hand!(params.require(:value))
    redirect_back_or_to root_path, notice: "Company renamed to #{company.name}."
  rescue ActiveRecord::RecordInvalid => error
    redirect_back_or_to root_path, alert: error.record.errors.full_messages.to_sentence
  end
end
