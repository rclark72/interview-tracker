# The owner's answer to a Merge suggestion of any kind. "Merge…" opens the hand merge picker
# (MergesController); "Not the same" keeps them apart, and never merges them automatically
# (Merge.not_same?).
class MergeSuggestionsController < ApplicationController
  include ReviewRedirect

  def update
    suggestion = MergeSuggestion.open.find(params[:id])
    return head(:unprocessable_entity) unless params.require(:decision) == "not_same"

    suggestion.not_the_same!
    back_after_review((suggestion.record if suggestion.record.is_a?(Opportunity)), notice: "Kept apart.")
  end
end
