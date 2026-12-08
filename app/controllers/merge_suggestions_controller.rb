# The owner's answer to a Merge suggestion. Merging opens the hand merge picker, which arrives with
# its own slice; "Not the same" keeps them apart.
class MergeSuggestionsController < ApplicationController
  include ReviewRedirect

  def update
    suggestion = MergeSuggestion.open.find(params[:id])
    return head(:unprocessable_entity) unless params.require(:decision) == "not_same"

    suggestion.not_the_same!
    back_after_review(suggestion.opportunity, notice: "Kept apart.")
  end
end
