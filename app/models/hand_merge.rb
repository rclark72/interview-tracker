# The owner merging two duplicates by hand (release one spec, sections 3 and 12): two
# Opportunities, two Companies or two Contacts. The other record goes into the kept one, which
# takes the picked value of each field that differs. Nothing that hangs off either side is lost:
# every Email, Interview, Participant, Stage change and Follow-up moves to the kept record.
#
# A merged-away Opportunity stays, pointing at the one it went into, so Emails that still reach
# it find their way. A merged-away Company or Contact is deleted once emptied.
class HandMerge
  class NotMergeable < StandardError; end

  Difference = Data.define(:field, :kept_value, :other_value) do
    # Which side's value a merge takes unless the owner picks: the kept one, unless it is blank.
    def default_pick
      kept_value.blank? && other_value.present? ? "other" : "kept"
    end
  end

  # fields: what the owner picks between, in the order the picker shows them; association
  # names stand for the record they point at.
  # unique_by: rows that already exist on the kept side under these columns are the same row,
  # so the other side's copy is dropped rather than moved.
  # special: associations moved by their own step below.
  Kind = Data.define(:fields, :unique_by, :special)

  KINDS = {
    Opportunity => Kind.new(
      fields: [ "stage", "company", "agency", *Opportunity::HAND_EDITABLE_FIELDS, "prep_notes" ],
      unique_by: { participants: %i[contact_id part], opportunity_emails: %i[email_id] },
      special: %i[locked_fields merge_suggestions merge_suggestions_as_other]
    ),
    Company => Kind.new(fields: %w[name notes], unique_by: {}, special: []),
    Contact => Kind.new(
      fields: %w[name employer],
      unique_by: { participants: %i[opportunity_id part], interview_contacts: %i[interview_id] },
      special: []
    )
  }.freeze

  attr_reader :kept, :other

  def self.mergeable?(record)
    KINDS.key?(record.class)
  end

  def initialize(kept, other)
    raise NotMergeable, "only two records of one kind merge" unless kept.class == other.class && self.class.mergeable?(kept)
    raise NotMergeable, "a record cannot merge with itself" if kept == other
    raise NotMergeable, "already merged" if kept.is_a?(Opportunity) && (kept.merged_into_id || other.merged_into_id)

    @kept = kept
    @other = other
    @kind = KINDS.fetch(kept.class)
  end

  # The fields whose values differ, each with both values.
  def differences
    @kind.fields.filter_map do |field|
      kept_value = kept.public_send(field)
      other_value = other.public_send(field)
      Difference.new(field:, kept_value:, other_value:) unless kept_value.presence == other_value.presence
    end
  end

  # picks: field => "kept" or "other". A field left out takes its default pick. Returns the
  # kept record.
  def merge!(picks = {})
    taken = differences.select { picks.fetch(_1.field, _1.default_pick).to_s == "other" }

    kept.transaction do
      move_associations
      if kept.is_a?(Opportunity)
        move_locks(taken)
        settle_merge_suggestions
        Opportunity.where(merged_into_id: other.id).update_all(merged_into_id: kept.id)
      end
      take_values(taken)
      finish_other
    end
    kept.reload
  end

  private

  def move_associations
    kept.class.reflect_on_all_associations(:has_many).each do |reflection|
      next if reflection.through_reflection? || @kind.special.include?(reflection.name)

      moving = other.association(reflection.name).scope.unscope(:order)
      if (columns = @kind.unique_by[reflection.name])
        existing = kept.association(reflection.name).scope.pluck(*columns).map { Array(_1) }.to_set
        moving.find_each { |row| row.destroy! if existing.include?(columns.map { row[_1] }) }
      end
      moving.update_all(reflection.foreign_key => kept.id)
      kept.association(reflection.name).reset
    end
  end

  # No lock is lost: the kept side keeps its own locks and takes each of the other side's, except
  # on a field whose values differ and whose kept value was picked.
  def move_locks(from_other)
    kept_over_other = differences.map(&:field) - from_other.map(&:field)
    (other.locked_field_names - kept.locked_field_names - kept_over_other).each do |field|
      kept.locked_fields.create!(field_name: field)
    end
    other.locked_fields.destroy_all
    kept.locked_fields.reset
  end

  # The pair's own suggestion is answered. The other side's suggestions with third Opportunities
  # move to the kept one, unless the kept one already has that pair.
  def settle_merge_suggestions
    pair = [ kept.id, other.id ].sort
    MergeSuggestion.where(opportunity_id: pair.first, other_opportunity_id: pair.last).update_all(state: "merged")

    MergeSuggestion.involving(other).where.not(opportunity_id: pair.first, other_opportunity_id: pair.last).find_each do |suggestion|
      third_id = (suggestion.opportunities.map(&:id) - [ other.id ]).first
      low, high = [ kept.id, third_id ].sort
      if MergeSuggestion.exists?(opportunity_id: low, other_opportunity_id: high)
        suggestion.destroy!
      else
        suggestion.update!(opportunity_id: low, other_opportunity_id: high)
      end
    end
  end

  def take_values(taken)
    taken.each do |difference|
      next if difference.field == "stage"

      kept.public_send("#{difference.field}=", difference.other_value)
    end
    kept.save!
    stage = taken.find { _1.field == "stage" }
    kept.change_stage_by_hand!(stage.other_value) if stage
  end

  def finish_other
    if other.is_a?(Opportunity)
      other.update!(merged_into: kept)
    else
      other.reload.destroy!
    end
  end
end
