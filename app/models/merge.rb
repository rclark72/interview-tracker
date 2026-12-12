# A Merge of two Opportunities, two Companies, two Agencies or two Contacts, by hand or automatic,
# kept with the journal of what it moved so that it can be undone with no time limit
# (docs/adr/0004-every-merge-automatic-and-undoable.md). HandMerge makes every one; an
# AutomaticMerge also leaves a Flag. Undoing it, from its Flag or from the history on the page of
# the record that carried on, splits the two apart again: the merged-away record gets back what it
# had, anything that arrived since stays on the kept one, and the pair is marked not the same, so
# it is never merged automatically again unless the owner renames one to the other's name
# (OrganizationName#rename_by_hand!); the Opportunity merges a Company merge caused, undone along with it,
# are not marked. Either Undo answers both, and removes the Suggested changes the Merge made;
# where the owner used one, the value it replaced comes back.
#
# Hand merges made before every Merge was recorded have none, so they stay permanent.
class Merge < ApplicationRecord
  STATES = { merged: "merged", undone: "undone" }.freeze

  belongs_to :kept, polymorphic: true
  belongs_to :other, polymorphic: true
  belongs_to :email, optional: true
  # The Company merge that caused this Opportunity merge (AutomaticMerge); and, on a Company
  # merge, the Opportunity merges it caused.
  belongs_to :caused_by, class_name: "Merge", optional: true
  has_many :caused, class_name: "Merge", foreign_key: :caused_by_id, inverse_of: :caused_by, dependent: :nullify
  has_many :flags, as: :record, dependent: :destroy
  # The conflicts it left for the owner (HandMerge#suggestions); undoing it removes them.
  has_many :suggested_changes, dependent: :destroy

  enum :state, STATES, validate: true

  # The Merges not undone that the history on opportunity's page shows: those it carried on from,
  # or its Company or Agency did, or anyone taking part in it.
  def self.in_history_of(opportunity)
    merged.where(kept: opportunity)
          .or(merged.where(kept: Company.where(id: opportunity.company_id)))
          .or(merged.where(kept: Agency.where(id: opportunity.agency_id)))
          .or(merged.where(kept: Contact.taking_part_in(Opportunity.where(id: opportunity.id))))
  end

  # The Merges not undone whose Company, Agency or Contact that carried on is on no Opportunity
  # now, so no history shows them; the Review list does instead. One whose record that carried on has
  # since been merged away itself waits for that Merge to be undone first.
  def self.in_no_history
    live = Opportunity.unmerged
    merged.where(kept: Company.unmerged.where.not(id: live.where.not(company_id: nil).select(:company_id)))
          .or(merged.where(kept: Agency.unmerged.where.not(id: live.where.not(agency_id: nil).select(:agency_id))))
          .or(merged.where(kept: Contact.unmerged.where.not(id: Contact.taking_part_in(live).select(:id))))
  end

  # Whether the pair was called not the same: the owner said so of a Merge suggestion, or a Merge
  # of the two was undone. An Opportunity merge a Company merge caused, undone only along with it,
  # doesn't count; undone from its own Flag, it left a Merge suggestion that does.
  def self.not_same?(first, second)
    by_itself = undone.where(caused_by_id: nil)
    by_itself.where(kept: first, other: second).or(by_itself.where(kept: second, other: first)).exists? ||
      MergeSuggestion.not_same.of_pair(first, second).exists?
  end

  # Whether the two merged were Opportunities, rather than Companies, Agencies or Contacts.
  def of_opportunities? = kept_type == "Opportunity"

  # The Opportunity the Merge is about, for its Flag (release one spec, section 12): the one that
  # carried on, wherever it went since; for two Contacts, the latest Opportunity not merged away
  # that the one that carried on takes part in. Merges of Companies and Agencies are about none.
  def opportunity
    case kept
    when Opportunity then kept.kept_opportunity
    when Contact then kept.latest_opportunity
    end
  end

  # The email addresses the merged-away record had: a Contact gave theirs to the kept one.
  def other_addresses = Journal.of(self).other_addresses

  # Each conflict a HandMerge left becomes a Suggested change from it on the one that carried on.
  def suggest!(differences)
    differences.each do |difference|
      suggested_changes.create!(record: kept, field_name: difference.field, proposed_value: SuggestedChange.stored(difference.left))
    end
  end

  # Splits the two apart again, answers its open Flag, and marks the pair not the same. Refused
  # once the kept record has itself been merged away. The Opportunity merges a Company merge caused
  # are split first, latest first, but not marked not the same: they were made only because the
  # Companies were one, and the owner judged only the Companies. One that can't be split, because
  # its kept Opportunity has been merged away since, stays, with its Flag.
  def undo!
    raise Flag::CannotUndo, "it was already undone" if undone?
    if kept.merged_into_id
      raise Flag::CannotUndo, "#{kept.display_name} has been merged into another #{kept.model_name.human.titleize} since"
    end

    transaction do
      caused.merged.order(id: :desc).select(&:undoable?).each { _1.split! }
      split!.mark_not_same!
    end
  end

  def undoable? = merged? && !kept.merged_into_id

  protected

  # Returns the Journal, split.
  def split!
    moved = Journal.of(reload)
    moved.split!
    suggested_changes.each(&:take_back!)
    suggested_changes.destroy_all
    update!(state: :undone)
    flags.open.update_all(state: "undone", updated_at: Time.current)
    moved.queue_after_undo
    moved
  end
end
