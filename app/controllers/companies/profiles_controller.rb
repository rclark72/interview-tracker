# The Company profile, from the Company panel of an Opportunity: "Look up again", and "Wrong
# company", which clears it and, given the right website, looks it up again from there. While the
# LLM key in use can't search, the lookup is skipped and the notice says why.
class Companies::ProfilesController < ApplicationController
  def create
    company = Company.find(params[:company_id])
    profile = company.look_up_profile_later
    redirect_back_or_to root_path, notice: profile.skipped? ? profile.failure_reason : "Looking up #{company.name}. It takes a minute or so."
  end

  def update
    company = Company.find(params[:company_id])
    profile = company.profile || company.build_profile
    profile.wrong_company!(given_website: params[:website])
    if profile.given_website
      profile = company.look_up_profile_later
      redirect_back_or_to root_path, notice: profile.skipped? ? profile.failure_reason : "Looking up #{company.name} at #{profile.given_website}."
    else
      redirect_back_or_to root_path, notice: "Company profile cleared."
    end
  rescue ActiveRecord::RecordInvalid => error
    redirect_back_or_to root_path, alert: error.record.errors.full_messages.to_sentence
  end
end
