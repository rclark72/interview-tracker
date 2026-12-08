# A hand merge of two Opportunities, from a Merge suggestion, the Opportunity page or a card
# dropped onto another on the Home board.
class Opportunities::MergesController < MergesController
  private

  def merge_scope
    Opportunity.unmerged.includes(:company, :agency)
  end

  # Suggested first (open Merge suggestions with this one, each with its reason), then the others
  # at the same Company, then everything else, most recently changed first.
  def picker_groups
    others = merge_scope.where.not(id: @record.id).order(updated_at: :desc).to_a
    @reasons = MergeSuggestion.involving(@record).open.each_with_object({}) do |suggestion, reasons|
      reasons[suggestion.opportunity_id == @record.id ? suggestion.other_opportunity_id : suggestion.opportunity_id] = suggestion.reason
    end
    suggested, rest = others.partition { @reasons.key?(_1.id) }
    same_company, rest = rest.partition { @record.company_id && _1.company_id == @record.company_id }
    [ [ "Suggested", suggested ], [ "Same Company", same_company ], [ "Everything else", rest ] ].reject { _2.empty? }
  end

  def after_merge_path(opportunity)
    opportunity_path(opportunity)
  end
end
