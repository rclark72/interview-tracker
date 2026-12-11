# Merges two Opportunities on its own when it is sure they are the same
# (docs/adr/0002-automatic-merges.md). It is sure only when:
# - an Email revealed the Company of one, that Company has no other live Opportunity than the two,
#   and their Role titles are similar or either is blank; or
# - the two are at one Company, with the same Agency or none, and either the same Role title, or
#   no other live Opportunity there and no Role title on one of them (a blank title can't be told
#   apart, and an applicant tracking system's receipt often names none).
# Never for a pair called not the same (Merge.not_same?: the owner said so, or a Merge of the two
# was undone), nor when both sides locked a field with different values. Anything less sure stays
# a Merge suggestion.
#
# The merge is a HandMerge with the default picks, except that a Locked field keeps the owner's
# value. ADR 0004 drops the picks and the locked-conflict exception; both stay until slice M2
# (https://github.com/rclark72/interview-tracker/issues/199) turns conflicts into Suggested
# changes, as until then only the owner can pick between two locked values.
#
# It is recorded as a Merge, like every other, and leaves a Flag; undoing either splits the two
# apart again (Merge#undo!).
class AutomaticMerge
  # Merges the two when sure, returning the Merge, else nil. revealed: an Email has just revealed
  # the Company of one of them.
  def self.merge_if_sure!(first, second, revealed:, email: nil)
    return unless sure?(first, second, revealed:)

    hand = HandMerge.between(first, second)
    Merge.transaction do
      hand.merge_automatically!(picks(hand), email:, reason: revealed ? :revealed_company : :similar_role).tap do |merge|
        Flag.create!(record: merge, change_kind: :merged, reason: :automatic_merge, email:)
      end
    end
  end

  def self.sure?(first, second, revealed:)
    return false if first.id == second.id || !live?(first) || !live?(second)
    return false if first.company_id.nil? || first.company_id != second.company_id
    return false if Merge.not_same?(first, second)
    return false if locked_conflict?(first, second)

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

  # Both sides locked a field and hold different values in it: only the owner can pick.
  def self.locked_conflict?(first, second)
    (first.locked_field_names & second.locked_field_names).any? { first[_1].presence != second[_1].presence }
  end

  # The default picks, except that a field locked on one side only keeps that side's value.
  def self.picks(hand)
    hand.differences.select(&:pickable?).each_with_object({}) do |difference, picks|
      field = difference.field
      if hand.kept.locked_field?(field)
        picks[field] = "kept"
      elsif hand.other.locked_field?(field)
        picks[field] = "other"
      end
    end
  end

  # Checks each open Merge suggestion of two Opportunities once against the rules, and merges the
  # pairs it is sure of.
  def self.sweep_open_suggestions!
    MergeSuggestion.open.where(record_type: "Opportunity").order(:id).pluck(:id).each do |id|
      suggestion = MergeSuggestion.open.find_by(id:)
      next unless suggestion

      revealed = suggestion.reason == MergeSuggestion::REASONS[:revealed_company]
      merge_if_sure!(suggestion.record, suggestion.other_record, revealed:, email: suggestion.email)
    end
  end
end
