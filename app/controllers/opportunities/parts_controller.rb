# The owner correcting a Contact's parts on an Opportunity from the People list (update), which
# locks them so email adds no other part, and unlocking them again (destroy).
class Opportunities::PartsController < ApplicationController
  before_action :find_contact

  def update
    @opportunity.set_parts_by_hand!(@contact, params[:parts])
    redirect_to @opportunity, notice: "#{@contact.display_name}'s parts saved and locked: email won't add others."
  rescue ArgumentError
    redirect_to @opportunity, alert: "Pick at least one part for #{@contact.display_name}."
  end

  def destroy
    @opportunity.unlock_parts!(@contact)
    redirect_to @opportunity, notice: "#{@contact.display_name}'s parts unlocked: email can add others again."
  end

  private

  def find_contact
    @opportunity = Opportunity.find(params[:opportunity_id])
    @contact = @opportunity.contacts.find(params[:contact_id])
  end
end
