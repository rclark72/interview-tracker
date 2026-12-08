# The owner's answer to a Suggested change: use the Email's value, or keep their own.
class SuggestedChangesController < ApplicationController
  include ReviewRedirect

  def update
    change = SuggestedChange.open.find(params[:id])
    label = helpers.field_label(change.field_name)
    notice =
      case params.require(:decision)
      when "use" then change.use! && "#{label} updated from the Email."
      when "keep" then change.keep! && "#{label} kept as it was."
      else return head(:unprocessable_entity)
      end
    back_after_review(change.record, notice:)
  end
end
