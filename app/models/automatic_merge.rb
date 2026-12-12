# Merges two records on its own when it is sure they are the same
# (docs/adr/0004-every-merge-automatic-and-undoable.md). It is sure of two Companies or two Agencies
# when the owner renames one to the other's name (renamed!), and, in the one-time pass, of two made
# with one name before legal suffixes were set aside (same_name!). It is sure of two Opportunities, by
# the strict rules ADR 0004 keeps from release one (release one spec, section 9), only when:
# - an Email revealed the Company of one, that Company has no other live Opportunity than the two,
#   and their Role titles are similar or either is blank; or
# - the two are at one Company, whatever their Agencies, and either the same Role title, or no
#   other live Opportunity there and no Role title on one of them (a blank title can't be told
#   apart, and an applicant tracking system's receipt often names none). The Agency is left out
#   because the Company's own mail rarely names the recruiter who brought the owner in.
# Never for a pair called not the same (Merge.not_same?: the owner said so, or a Merge of the two
# was undone), except when the owner renames one to the other's name: that rename is the owner's
# newer word (renamed!). Anything less sure stays a Merge suggestion.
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

    merge!(HandMerge.between(first, second), reason: revealed ? :revealed_company : :similar_role, email:, caused_by:)
  end

  # Makes hand's Merge on the tracker's own and raises its Flag, together, so no Automatic merge
  # stands without the Flag that undoes it. reason: one of MergeSuggestion::REASONS. caused_by: the
  # Company merge that brought it about. flag_reason: the Flag's, :renamed_to_taken_name after a
  # rename. A block runs with the Merge inside the same transaction, for what follows from it
  # (AutomaticCompanyMerge.cascade!). Returns the Merge.
  def self.merge!(hand, reason:, email: nil, caused_by: nil, renamed_to: nil, flag_reason: :automatic_merge)
    Merge.transaction(requires_new: true) do
      hand.merge_automatically!(email:, reason:, renamed_to:).tap do |merge|
        merge.update!(caused_by:) if caused_by
        Flag.create!(record: merge, change_kind: :merged, reason: flag_reason, email:)
        yield merge if block_given?
      end
    end
  end

  # The owner renamed a Company or an Agency to name, which another of its kind already has
  # (OrganizationName#rename_by_hand!), so the two are the same: the renamed one goes into the
  # other, which keeps its name. The old name leaves no Suggested change, as the owner has just
  # replaced it; the name as typed does, when it reads otherwise than the kept one's. A pair once
  # called not the same merges too, as the owner's rename is newer than that word. Returns the Merge.
  def self.renamed!(renamed, namesake, name:)
    merge!(HandMerge.new(namesake, renamed), reason: :renamed, renamed_to: name, flag_reason: :renamed_to_taken_name)
  end

  # Two Companies, or two Agencies, made with one name before names matched with legal suffixes and
  # punctuation aside (OrganizationName), which the name rule would never have made: the one-time
  # pass (ExistingDuplicates) merges other into kept, the older. A Company merge brings along the
  # Opportunities it leaves surely the same (AutomaticCompanyMerge.merge!). Returns the Merge.
  def self.same_name!(kept, other)
    return AutomaticCompanyMerge.merge!(kept, other, reason: :same_name) if kept.is_a?(Company)

    merge!(HandMerge.new(kept.reload, other.reload), reason: :same_name)
  end

  def self.sure?(first, second, revealed:)
    return false if first.id == second.id || !live?(first) || !live?(second)
    return false if first.company_id.nil? || first.company_id != second.company_id
    return false if Merge.not_same?(first, second)

    blank_title = first.role_title.blank? || second.role_title.blank?
    if revealed
      only_pair?(first) && (blank_title || RoleTitle.similar?(first.role_title, second.role_title))
    else
      RoleTitle.same?(first.role_title, second.role_title) || (blank_title && only_pair?(first))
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
