# The owner's answer to a Suggested change: use the value its Email or Merge proposed, or keep
# their own.
class SuggestedChangesController < ApplicationController
  include ReviewRedirect

  def update
    change = SuggestedChange.open.find(params[:id])
    label = helpers.field_label(change.field_name)
    source = change.merge ? "the Merge" : "the Email"
    notice =
      case params.require(:decision)
      when "use" then change.use! && "#{label} updated from #{source}."
      when "keep" then change.keep! && "#{label} kept as it was."
      else return head(:unprocessable_entity)
      end
    back_after_review((change.record if change.record.is_a?(Opportunity)), notice:)
  end
end
