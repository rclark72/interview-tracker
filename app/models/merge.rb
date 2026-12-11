# A Merge of two Opportunities, two Companies or two Contacts, by hand or automatic, kept with the
# journal of what it moved so that it can be undone with no time limit
# (docs/adr/0004-every-merge-automatic-and-undoable.md). HandMerge makes every one; an
# AutomaticMerge also leaves a Flag. Undoing it, from its Flag or from the history on the page of
# the record that carried on, splits the two apart again: the merged-away record gets back what it
# had, anything that arrived since stays on the kept one, and the pair is marked not the same, so
# it is never merged automatically again. Either Undo answers both.
#
# Hand merges made before every Merge was recorded have none, so they stay permanent.
class Merge < ApplicationRecord
  STATES = { merged: "merged", undone: "undone" }.freeze

  belongs_to :kept, polymorphic: true
  belongs_to :other, polymorphic: true
  belongs_to :email, optional: true
  has_many :flags, as: :record, dependent: :destroy

  enum :state, STATES, validate: true

  # Whether the pair was called not the same: the owner said so of a Merge suggestion, or a Merge
  # of the two was undone.
  def self.not_same?(first, second)
    return true if undone.where(kept: first, other: second).or(undone.where(kept: second, other: first)).exists?
    return false unless first.is_a?(Opportunity)

    MergeSuggestion.not_same.exists?(opportunity_id: [ first.id, second.id ].min, other_opportunity_id: [ first.id, second.id ].max)
  end

  # The merged-away record's name. A Contact known only by email address gave theirs to the kept
  # one, so it is read from the journal.
  def other_display_name
    other.display_name || ContactAddress.where(id: journal.dig("rows", "addresses")).pick(:address)
  end

  # Splits the two apart again, and answers its open Flag. Refused once the kept record has
  # itself been merged away.
  def undo!
    raise Flag::CannotUndo, "it was already undone" if undone?
    if kept.merged_into_id
      raise Flag::CannotUndo, "#{kept.display_name} has been merged into another #{kept.model_name.human.titleize} since"
    end

    transaction do
      Journal.new(kept, other, journal).split!
      update!(state: :undone)
      flags.open.update_all(state: "undone", updated_at: Time.current)
    end
    after_undo
  end

  private

  # What a Merge queues afterwards, it queues again for the two now apart: the kept Company's
  # profile is looked up again for the domains it has left, and both Contacts' Interviews get fresh
  # Interviewer briefs (contact profiles spec, section 8).
  def after_undo
    case kept
    when Company then kept.look_up_profile_later
    when Contact
      [ kept, other ].each do |contact|
        profile = ContactProfile.find_by(contact_id: contact.id)
        InterviewerBriefs.write_later(profile) if profile
      end
    end
  end
end
