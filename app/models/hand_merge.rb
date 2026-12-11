# A Merge of two duplicates, made by the owner from the merge dialog or by the tracker on its own
# (AutomaticMerge): two Opportunities, two Companies or two Contacts (release one spec, sections 3
# and 12). Nothing that hangs off either side is lost: every Email, Interview, Participant, Stage
# change and Follow-up moves to the record that carries on. Two Interviews that are the same
# conversation become one (see InterviewDuplicates).
#
# No details are picked (docs/adr/0004-every-merge-automatic-and-undoable.md). The record that
# carries on keeps its filled values and takes the other's where its own are empty. Where both have
# a different value, the one not kept becomes a Suggested change on it, from the Merge, and a
# Locked field keeps the owner's value. An Opportunity's Stage is always the one furthest along.
# The one pick left is between two Contacts' different confirmed Contact profiles, which the owner
# settles on the confirm screen (settled_profile).
#
# The merged-away record stays, pointing at the one it went into, so Emails that still reach an
# Opportunity find their way and Undo can bring any of them back. Every Merge is recorded as a
# Merge with the journal of what moved.
class HandMerge
  class NotMergeable < StandardError; end

  # A field whose values differ, and how the Merge settles it. taken: the side whose value the one
  # that carries on ends up with, "kept" or "other". locked: whether that value is the owner's,
  # from a Locked field.
  Difference = Data.define(:field, :kept_value, :other_value, :taken, :locked) do
    def initialize(field:, kept_value:, other_value:, taken:, locked: false)
      super
    end

    def value = taken == "kept" ? kept_value : other_value

    # The value of the side not taken.
    def left = taken == "kept" ? other_value : kept_value

    # Whether the value not taken becomes a Suggested change: one is there, and the field is not
    # the Stage, which is always the furthest along.
    def suggested? = field != "stage" && left.present?

    # Whether the one that carries on takes the other's value into an empty field.
    def filled? = taken == "other" && kept_value.blank?
  end

  # fields: what a Merge settles, in the order the confirm screen shows them; association names
  # stand for the record they point at.
  # unique_by: rows that already exist on the kept side under these columns are the same row,
  # so the other side's copy is dropped rather than moved.
  # moved_separately: associations moved by their own step below, not with the rest. The Merges a
  # record kept or was merged away by never move: each stays with the pair it joined.
  # keeps: what a merge keeps from both sides, in the owner's words.
  Kind = Data.define(:fields, :unique_by, :moved_separately, :keeps)

  KINDS = {
    Opportunity => Kind.new(
      fields: [ "stage", "company", "agency", *Opportunity::HAND_EDITABLE_FIELDS, "notes" ],
      unique_by: { participants: %i[contact_id part], opportunity_emails: %i[email_id] },
      moved_separately: %i[locked_fields merge_suggestions merge_suggestions_as_other],
      keeps: "every Email, Interview, Participant, Stage change and Follow-up"
    ),
    Company => Kind.new(
      fields: %w[name], unique_by: {}, moved_separately: [],
      keeps: "every Opportunity, Contact and email domain"
    ),
    # Their Contact profiles are settled separately (merge_profiles).
    Contact => Kind.new(
      fields: %w[name employer],
      unique_by: { participants: %i[opportunity_id part], interview_contacts: %i[interview_id],
                   rejected_linkedin_urls: %i[linkedin_url], possible_matches: %i[linkedin_url] },
      moved_separately: [],
      keeps: "every email address, Participant and Interview"
    )
  }.freeze

  # Who made a Merge, and why: the owner by hand, or the tracker on its own (AutomaticMerge) from
  # an Email. reason: one of MergeSuggestion::REASONS, for the Merge suggestion that marks two
  # Opportunities not the same once the Merge is undone.
  Origin = Data.define(:automatic, :email, :reason)
  BY_HAND = Origin.new(automatic: false, email: nil, reason: :merged_by_hand)

  attr_reader :kept, :other, :kind, :settled_profile

  # A merge of two records where the right one carries on: of two Opportunities, the one whose
  # Stage is furthest along, or the older one when neither is further; of two Companies or two
  # Contacts, the first.
  # settled_profile: as new takes it.
  def self.between(first, second, settled_profile: nil)
    return new(first, second, settled_profile:) unless first.is_a?(Opportunity) && second.is_a?(Opportunity)

    new(*[ first, second ].sort_by { |opportunity| [ -progress(opportunity), opportunity.id ] }, settled_profile:)
  end

  def self.progress(opportunity)
    Stage.progress(opportunity.stage, before_ghosted: StageChanges.before_ghosted(opportunity))
  end

  # settled_profile: one of two Contacts' Contact profiles that the owner said is the merged
  # Contact's, on the confirm screen or from "This is already {other Contact}. Merge them?"
  # (contact profiles spec, section 8). Only two Contacts have one.
  def initialize(kept, other, settled_profile: nil)
    raise NotMergeable, "only two records of one kind merge" unless kept.class == other.class && KINDS.key?(kept.class)
    raise NotMergeable, "a record cannot merge with itself" if kept == other
    raise ArgumentError, "only two Contacts have a Contact profile settled" if settled_profile && !kept.is_a?(Contact)

    @kept = kept
    @other = other
    @kind = KINDS.fetch(kept.class)
    @settled_profile = settled_profile if settled_profile && [ kept.profile, other.profile ].include?(settled_profile)
    raise NotMergeable, "already merged" if kept.merged_into_id || other.merged_into_id
  end

  # The fields whose values differ, each with both values and the side the Merge takes.
  def differences
    @differences ||= kind.fields.filter_map do |field|
      kept_value = kept.public_send(field)
      other_value = other.public_send(field)
      next if kept_value.presence == other_value.presence
      next Difference.new(field:, kept_value:, other_value:, taken: furthest_stage) if field == "stage"

      Difference.new(field:, kept_value:, other_value:, **settle(field, kept_value))
    end
  end

  # What the one that carries on takes from the other, into fields of its own that are empty.
  def filled = differences.select { _1.field != "stage" && _1.filled? }

  # The conflicts, each of which becomes a Suggested change on the one that carries on.
  def suggestions = differences.select(&:suggested?)

  # The two Contacts' Contact profiles when the owner has to say which is theirs: both confirmed,
  # different, and neither settled. Otherwise the Merge keeps the settled one, or the only
  # confirmed one, or the kept side's (ContactProfile.merge!).
  def profiles_to_pick
    return [] unless kept.is_a?(Contact) && settled_profile.nil?

    profiles = [ kept.profile, other.profile ]
    return [] unless profiles.all? { _1&.confirmed? } && profiles.map(&:linkedin_url).uniq.size == 2

    profiles
  end

  # Moves everything and records the Merge, made by the owner. Returns the Merge.
  def merge! = perform(BY_HAND)

  # The same, made by the tracker on its own (AutomaticMerge). email: the Email that showed the
  # two are the same; reason: one of MergeSuggestion::REASONS.
  def merge_automatically!(email:, reason:)
    perform(Origin.new(automatic: true, email:, reason:))
  end

  # The associations whose rows move from the other record to the kept one with the rest.
  def moving_associations
    kept.class.reflect_on_all_associations(:has_many).reject do |reflection|
      reflection.through_reflection? || moved_separately?(reflection.name) || reflection.klass == Merge
    end
  end

  private

  # Moves everything and records the Merge, then queues what its kind queues after a Merge
  # (Merge::Journal#queue_after_merge). Besides moving rows, two Contacts' Contact profiles become
  # one, and two Interviews of one Opportunity that are the same conversation become one. Each
  # conflict becomes a Suggested change from the Merge, so undoing it removes them.
  def perform(origin)
    merge = kept.transaction do
      journal = Merge::Journal.before(self, reason: origin.reason)
      move_associations
      merge_profiles if kept.is_a?(Contact)
      InterviewDuplicates.collapse!(kept) if kept.is_a?(Opportunity)
      move_locks if moved_separately?(:locked_fields)
      MergeSuggestion.reassign(from: other, to: kept) if moved_separately?(:merge_suggestions)
      take_values
      finish_other
      Merge.create!(kept:, other:, automatic: origin.automatic, email: origin.email, journal: journal.after!.to_h).tap do |merge|
        suggestions.each do |difference|
          merge.suggested_changes.create!(record: kept, field_name: difference.field,
                                          proposed_value: SuggestedChange.stored(difference.left))
        end
      end
    end
    Merge::Journal.of(merge).queue_after_merge
    kept.reload
    merge
  end

  # Which side's value a field keeps: a Locked field's, the kept side's when both locked it;
  # otherwise the kept side's, unless it is empty.
  def settle(field, kept_value)
    kept_locked = locked?(kept, field)
    other_locked = locked?(other, field)
    return { taken: "kept", locked: true } if kept_locked
    return { taken: "other", locked: true } if other_locked

    { taken: kept_value.blank? ? "other" : "kept" }
  end

  def locked?(record, field) = record.respond_to?(:locked_field?) && record.locked_field?(field)

  # The two Contacts' Contact profiles become one: the settled one, or as ContactProfile.merge!
  # picks; then their Possible matches and searches (LinkedinSearch.merged!).
  def merge_profiles
    ContactProfile.merge!(kept, other, picked: settled_profile)
    LinkedinSearch.merged!(kept, other)
  end

  # Each side's copy of what moved is read afresh, so neither is validated against rows it no
  # longer has.
  def move_associations
    moving_associations.each do |reflection|
      moving = other.association(reflection.name).scope.unscope(:order)
      if (columns = kind.unique_by[reflection.name])
        existing = kept.association(reflection.name).scope.pluck(*columns).map { Array(_1) }.to_set
        moving.find_each { |row| row.destroy! if existing.include?(columns.map { row[_1] }) }
      end
      moving.update_all(reflection.foreign_key => kept.id)
      kept.association(reflection.name).reset
      other.association(reflection.name).reset
    end
  end

  # No lock is lost: the kept side keeps its own locks and takes each of the other side's, except
  # on a field whose values differ and where the kept side's value stays.
  def move_locks
    kept_over_other = differences.select { _1.taken == "kept" }.map(&:field)
    (other.locked_field_names - kept.locked_field_names - kept_over_other).each do |field|
      kept.locked_fields.create!(field_name: field)
    end
    other.locked_fields.destroy_all
    kept.locked_fields.reset
  end

  # The side whose Stage is furthest along; the kept side on a tie.
  def furthest_stage
    self.class.progress(other) > self.class.progress(kept) ? "other" : "kept"
  end

  # Kind fields are attributes, the Stage aside, which moves as a Stage change.
  def take_values
    from_other = differences.select { _1.taken == "other" }
    from_other.each do |difference|
      next if difference.field == "stage"

      kept.public_send("#{difference.field}=", difference.other_value)
    end
    kept.save!
    stage = from_other.find { _1.field == "stage" }
    StageChanges.by_hand!(kept, stage.other_value) if stage
  end

  def finish_other
    other.class.where(merged_into_id: other.id).update_all(merged_into_id: kept.id)
    other.update!(merged_into: kept)
  end

  def moved_separately?(association)
    kind.moved_separately.include?(association)
  end
end
