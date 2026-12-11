# Everything waiting on the owner (release one spec, section 12): open Flags, Suggested changes
# and Merge suggestions, oldest first within each group. Below them, not counted as waiting, the
# Merges of Companies and Contacts that are on no Opportunity now, so that each can still be
# undone (Merge.in_no_history).
class ReviewList
  def flags
    @flags ||= Flag.open.includes(:record, email: :opportunities).order(:id).to_a
  end

  def suggested_changes
    @suggested_changes ||= SuggestedChange.open.includes(:record, :email, :merge).order(:id).to_a
  end

  def merge_suggestions
    @merge_suggestions ||= MergeSuggestion.open.includes(:opportunity, :other_opportunity, :email).order(:id).to_a
  end

  def merges_in_no_history
    @merges_in_no_history ||= Merge.in_no_history.includes(:kept, :other).order(:id).to_a
  end

  def count
    flags.size + suggested_changes.size + merge_suggestions.size
  end

  def empty?
    count.zero?
  end

  # The Opportunities with something open, for the dot on their cards.
  def opportunity_ids
    @opportunity_ids ||= Set.new(
      flags.filter_map { _1.opportunity&.id } +
      suggested_changes.filter_map { _1.record_id if _1.record_type == "Opportunity" } +
      merge_suggestions.flat_map { [ _1.opportunity_id, _1.other_opportunity_id ] }
    )
  end

  def open_items?(opportunity)
    opportunity_ids.include?(opportunity.id)
  end

  # The items about one Opportunity, for its page.
  def for(opportunity)
    self.class::Scoped.new(
      flags: flags.select { _1.opportunity&.id == opportunity.id },
      suggested_changes: suggested_changes.select { _1.record == opportunity },
      merge_suggestions: merge_suggestions.select { _1.opportunities.include?(opportunity) },
      merges_in_no_history: []
    )
  end

  Scoped = Data.define(:flags, :suggested_changes, :merge_suggestions, :merges_in_no_history) do
    def count = flags.size + suggested_changes.size + merge_suggestions.size
    def empty? = count.zero?
  end
end
