# Unlocking a field lets email update it again, as a Suggested change when it has a value.
class Opportunities::LocksController < ApplicationController
  def destroy
    opportunity = Opportunity.find(params[:opportunity_id])
    opportunity.unlock_field!(params[:name])
    redirect_to opportunity, notice: "#{helpers.field_label(params[:name])} unlocked: email can suggest changes to it again."
  rescue LockableFields::FieldNotEditable => error
    redirect_to opportunity, alert: error.message
  end
end
