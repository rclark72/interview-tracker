# A hand edit of a Role field or the offer note. Editing locks the field.
class Opportunities::FieldsController < ApplicationController
  def update
    opportunity = Opportunity.find(params[:opportunity_id])
    opportunity.edit_by_hand!(params[:name], params[:value])
    redirect_to opportunity, notice: "#{helpers.field_label(params[:name])} saved and locked: email won't change it."
  rescue LockableFields::FieldNotEditable, ActiveRecord::RecordInvalid => error
    redirect_to opportunity, alert: error.message
  end
end
