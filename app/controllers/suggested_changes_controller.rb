# The owner's answer to a Suggested change: use the value its Email or Merge proposed, or keep
# their own.
class SuggestedChangesController < ApplicationController
  include ReviewRedirect

  def update
    change = SuggestedChange.open.find(params[:id])
    label = helpers.field_label(change.field_name)
    notice =
      case params.require(:decision)
      when "use" then change.use! && "#{label} updated from the #{change.source.model_name.human}."
      when "keep" then change.keep! && "#{label} kept as it was."
      else return head(:unprocessable_entity)
      end
    back_after_review(change.opportunity, notice:)
  end
end
