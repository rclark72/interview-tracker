# Merges two records on its own when it is sure they are the same
# (docs/adr/0004-every-merge-automatic-and-undoable.md). This is the one way an Automatic merge is
# made, whatever showed the two are the same: merge! owns which one carries on, the "not the same"
# gate, the Flag and, for two Companies, the Opportunity merges that follow. The rules for being
# sure live with what shows it: a rename (OrganizationName#rename_by_hand!), a Company profile
# (AutomaticCompanyMerge), a Contact's name or Contact profile (AutomaticContactMerge), the one-time
# pass (ExistingDuplicates), and, here, two Opportunities.
#
# It is sure of two Opportunities, by the strict rules ADR 0004 keeps from release one (release one
# spec, section 9), only when:
# - an Email revealed the Company of one, that Company has no other live Opportunity than the two,
#   and their Role titles are similar or either is blank; or
# - the two are at one Company, with the same Agency or none, and either the same Role title, or
#   no other live Opportunity there and no Role title on one of them (a blank title can't be told
#   apart, and an applicant tracking system's receipt often names none).
# Never for a pair called not the same (Merge.not_same?: the owner said so, or a Merge of the two
# was undone), except when the owner renames one to the other's name: that rename is the owner's
# newer word. Anything less sure stays a Merge suggestion.
#
# The merge is a HandMerge, which settles every field the same way whoever merges: a conflict, two
# Locked fields with different values included, becomes a Suggested change. It is recorded as a
# Merge, like every other, and leaves a Flag; undoing either splits the two apart again
# (Merge#undo!). A Company merge then runs the Opportunity rules for the Opportunities it brings
# together, and those Merges are recorded as caused by it, so undoing it undoes them first.
class AutomaticMerge
  # Merges the two when sure, returning the Merge, else nil. revealed: an Email has just revealed
  # the Company of one of them. caused_by: the Company merge that left the two surely the same
  # (cascade!), which undoes this one first when it is undone.
  def self.merge_if_sure!(first, second, revealed:, email: nil, caused_by: nil)
    return unless sure?(first, second, revealed:)

    merge!(first, second, reason: revealed ? :revealed_company : :similar_role, email:, caused_by:)
  end

  # Makes the Merge of first and second on the tracker's own and raises its Flag, together, so no
  # Automatic merge stands without the Flag that undoes it. reason: one of MergeSuggestion::REASONS.
  # Which one carries on: of two Opportunities, the one furthest along, else the older
  # (HandMerge.between); after a rename (reason :renamed), first, the one already called that, which
  # keeps its name while renamed_to, the name the owner typed, may become a Suggested change; else
  # the older. settled_profile: of two Contacts, the Contact profile a paste settled
  # (AutomaticContactMerge). email: the Email that showed the two are the same. caused_by: the
  # Company merge that left two Opportunities surely the same. Returns the Merge, or nil when the
  # pair was called not the same or can no longer merge, such as one merged away since.
  def self.merge!(first, second, reason:, email: nil, caused_by: nil, renamed_to: nil, settled_profile: nil)
    return if reason != :renamed && Merge.not_same?(first, second)

    hand = carrying_on(first, second, reason:, settled_profile:)
    Merge.transaction(requires_new: true) do
      hand.merge_automatically!(email:, reason:, renamed_to:).tap do |merge|
        merge.update!(caused_by:) if caused_by
        Flag.create!(record: merge, change_kind: :merged, email:,
                     reason: reason == :renamed ? :renamed_to_taken_name : :automatic_merge)
        cascade!(merge) if merge.kept.is_a?(Company)
      end
    end
  rescue HandMerge::NotMergeable
    nil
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

  def self.carrying_on(first, second, reason:, settled_profile:)
    first.reload
    second.reload
    return HandMerge.new(first, second) if reason == :renamed
    return HandMerge.between(first, second) if first.is_a?(Opportunity)

    HandMerge.new(*[ first, second ].sort_by(&:id), settled_profile:)
  end

  # The Opportunities a Company merge brought over, each tried against those the kept Company
  # already had, by the rules above.
  def self.cascade!(company_merge)
    moved = Merge::Journal.of(company_merge).moved_ids(:opportunities)
    moved.each do |id|
      opportunity = Opportunity.find_by(id:)
      next unless opportunity && live?(opportunity)

      Opportunity.unmerged.where(company: company_merge.kept).where.not(id: moved).order(:id).find do |existing|
        merge_if_sure!(existing, opportunity, revealed: false, caused_by: company_merge)
      end
    end
  end
  private_class_method :carrying_on, :cascade!
end
