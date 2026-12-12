# The Company profile, from the Company panel of an Opportunity: "Look up again", and "Wrong
# company", which clears it and, given the right website, looks it up again from there. While the
# LLM key in use is failing or can't search, the lookup is held back and the notice says why.
class Companies::ProfilesController < ApplicationController
  not_available_in_demo :look_up_again, only: :create

  def create
    company = Company.find(params[:company_id])
    profile = company.look_up_profile_later(by_owner: true)
    redirect_back_or_to root_path, notice: looking_up_notice(profile, "Looking up #{company.name}. It takes a minute or so.")
  end

  def update
    company = Company.find(params[:company_id])
    profile = CompanyProfile.of(company)
    profile.wrong_company!(given_website: params[:website])
    if profile.given_website
      profile = company.look_up_profile_later(by_owner: true)
      redirect_back_or_to root_path, notice: looking_up_notice(profile, "Looking up #{company.name} at #{profile.given_website}.")
    else
      redirect_back_or_to root_path, notice: "Company profile cleared."
    end
  rescue ActiveRecord::RecordInvalid => error
    redirect_back_or_to root_path, alert: error.record.errors.full_messages.to_sentence
  end

  private

  # What a lookup on request says: that it is under way, or why it was held back.
  def looking_up_notice(profile, looking_up)
    profile.looking_up? ? looking_up : profile.failure_reason
  end
end
