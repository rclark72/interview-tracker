# A hand merge of two Opportunities, from a Merge suggestion, the Opportunity page or a card
# dropped onto another on the Home board.
class Opportunities::MergesController < MergesController
  private

  def merge_scope
    Opportunity.unmerged.includes(:company, :agency)
  end

  def candidates
    merge_scope.where.not(id: @record.id).order(updated_at: :desc)
  end

  def after_merge_path(opportunity)
    opportunity_path(opportunity)
  end
end
