# A Merge of two Opportunities, two Companies, two Agencies or two Contacts, by hand or automatic,
# kept with the journal of what it moved so that it can be undone with no time limit
# (docs/adr/0004-every-merge-automatic-and-undoable.md). HandMerge makes every one; an
# AutomaticMerge also leaves a Flag. Undoing it, from its Flag or from the history on the page of
# the record that carried on, splits the two apart again: the merged-away record gets back what it
# had, anything that arrived since stays on the kept one, and the pair is marked not the same, so
# it is never merged automatically again unless the owner renames one to the other's name
# (AutomaticMerge.renamed!). Either Undo answers both, and removes the Suggested
# changes the Merge made; where the owner used one, the value it replaced comes back.
#
# Hand merges made before every Merge was recorded have none, so they stay permanent.
class Merge < ApplicationRecord
  STATES = { merged: "merged", undone: "undone" }.freeze

  belongs_to :kept, polymorphic: true
  belongs_to :other, polymorphic: true
  belongs_to :email, optional: true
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
  # of the two was undone.
  def self.not_same?(first, second)
    undone.where(kept: first, other: second).or(undone.where(kept: second, other: first)).exists? ||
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

  # Splits the two apart again, and answers its open Flag. Refused once the kept record has
  # itself been merged away.
  def undo!
    raise Flag::CannotUndo, "it was already undone" if undone?
    if kept.merged_into_id
      raise Flag::CannotUndo, "#{kept.display_name} has been merged into another #{kept.model_name.human.titleize} since"
    end

    moved = Journal.of(self)
    transaction do
      moved.split!
      suggested_changes.each(&:take_back!)
      suggested_changes.destroy_all
      update!(state: :undone)
      flags.open.update_all(state: "undone", updated_at: Time.current)
    end
    moved.queue_after_undo
  end
end
