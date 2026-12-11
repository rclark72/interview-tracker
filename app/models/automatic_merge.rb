# Merges two Opportunities on its own when it is sure they are the same
# (docs/adr/0002-automatic-merges.md). It is sure only when:
# - an Email revealed the Company of one, that Company has no other live Opportunity than the two,
#   and their Role titles are similar or either is blank; or
# - the two are at one Company, with the same Agency or none, and either the same Role title, or
#   no other live Opportunity there and no Role title on one of them (a blank title can't be told
#   apart, and an applicant tracking system's receipt often names none).
# Never for a pair called not the same (Merge.not_same?: the owner said so, or a Merge of the two
# was undone). Anything less sure stays a Merge suggestion.
#
# The merge is a HandMerge, which settles every field the same way whoever merges: a conflict, two
# Locked fields with different values included, becomes a Suggested change
# (docs/adr/0004-every-merge-automatic-and-undoable.md).
#
# It is recorded as a Merge, like every other, and leaves a Flag; undoing either splits the two
# apart again (Merge#undo!). A Company merge (AutomaticCompanyMerge) runs these rules for the
# Opportunities it brings together, and its Merges are recorded as caused by it.
class AutomaticMerge
  # Merges the two when sure, returning the Merge, else nil. revealed: an Email has just revealed
  # the Company of one of them. caused_by: the Company merge that left the two surely the same
  # (AutomaticCompanyMerge), which undoes this one first when it is undone.
  def self.merge_if_sure!(first, second, revealed:, email: nil, caused_by: nil)
    return unless sure?(first, second, revealed:)

    hand = HandMerge.between(first, second)
    Merge.transaction do
      hand.merge_automatically!(email:, reason: revealed ? :revealed_company : :similar_role).tap do |merge|
        merge.update!(caused_by:) if caused_by
        Flag.create!(record: merge, change_kind: :merged, reason: :automatic_merge, email:)
      end
    end
  end

  def self.sure?(first, second, revealed:)
    return false if first.id == second.id || !live?(first) || !live?(second)
    return false if first.company_id.nil? || first.company_id != second.company_id
    return false if Merge.not_same?(first, second)

    blank_title = first.role_title.blank? || second.role_title.blank?
    if revealed
      only_pair?(first) && (blank_title || RoleTitle.similar?(first.role_title, second.role_title))
    else
      first.agency_id == second.agency_id &&
        (RoleTitle.same?(first.role_title, second.role_title) || (blank_title && only_pair?(first)))
    end
  end

  # Whether the pair are the only live Opportunities at their Company.
  def self.only_pair?(opportunity)
    Opportunity.unmerged.where(company_id: opportunity.company_id, stage: Extraction::Candidates::SHORTLIST_STAGES).count == 2
  end

  # Opportunities that are still going: open or Ghosted, and not merged away.
  def self.live?(opportunity)
    Extraction::Candidates::SHORTLIST_STAGES.include?(opportunity.stage) && opportunity.merged_into_id.nil?
  end

  # Checks each open Merge suggestion of two Opportunities once against the rules, and merges the
  # pairs it is sure of.
  def self.sweep_open_suggestions!
    MergeSuggestion.open.of_opportunities.order(:id).pluck(:id).each do |id|
      suggestion = MergeSuggestion.open.find_by(id:)
      next unless suggestion

      revealed = suggestion.reason == MergeSuggestion::REASONS[:revealed_company]
      merge_if_sure!(suggestion.record, suggestion.other_record, revealed:, email: suggestion.email)
    end
  end
end
