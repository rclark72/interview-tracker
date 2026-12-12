# A Merge of two duplicates, made by the owner from the merge dialog or by the tracker on its own
# (AutomaticMerge): two Opportunities, two Companies, two Agencies or two Contacts (release one
# spec, sections 3 and 12). Nothing that hangs off either side is lost: every Email, Interview,
# Participant, Stage change and Follow-up moves to the record that carries on. Two Interviews that
# are the same conversation become one (see InterviewDuplicates).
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

  # A field whose values differ, and how the Merge settles it. takes_other: whether the one that
  # carries on ends up with the other's value rather than its own. locked: whether that value is
  # the owner's, from a Locked field.
  Difference = Data.define(:field, :kept_value, :other_value, :takes_other, :locked) do
    def initialize(field:, kept_value:, other_value:, takes_other:, locked: false)
      super
    end

    def value = takes_other ? other_value : kept_value

    # The value of the side not taken.
    def left = takes_other ? kept_value : other_value

    # Whether the value not taken becomes a Suggested change: there is one.
    def suggested? = left.present?

    # Whether the one that carries on takes the other's value into an empty field.
    def filled? = takes_other && kept_value.blank?
  end

  # How each kind of record merges: the one list of the kinds that merge, and so of the kinds a
  # Merge suggestion names (MergeSuggestion) and a Merge records (Merge::Journal.for).
  # fields: what a Merge settles, besides an Opportunity's Stage (stage_difference), in the order
  # the confirm screen shows them; association names stand for the record they point at.
  # unique_by: rows that already exist on the kept side under these columns are the same row,
  # so the other side's copy is dropped rather than moved.
  # moved_separately: associations moved by their own step below, not with the rest. The Merges a
  # record kept or was merged away by never move: each stays with the pair it joined. Merge
  # suggestions move by their own step for every kind (MergeSuggestion.reassign).
  # keeps: what a merge keeps from both sides, in the owner's words.
  # journal: what a Merge of the kind records, gives back and queues (Merge::Journal).
  Kind = Data.define(:fields, :unique_by, :moved_separately, :keeps, :journal) do
    def initialize(fields:, keeps:, unique_by: {}, moved_separately: [], journal: Merge::Journal)
      super
    end
  end

  # Companies and Agencies merge alike.
  ORGANIZATION = Kind.new(fields: %w[name], keeps: "every Opportunity, Contact and email domain")

  KINDS = {
    Opportunity => Kind.new(
      fields: [ "company", "agency", *Opportunity::HAND_EDITABLE_FIELDS, "notes" ],
      unique_by: { participants: %i[contact_id part], opportunity_emails: %i[email_id] },
      moved_separately: %i[locked_fields],
      keeps: "every Email, Interview, Participant, Stage change and Follow-up",
      journal: Merge::Journal::Opportunities
    ),
    Company => ORGANIZATION.with(journal: Merge::Journal::Companies),
    Agency => ORGANIZATION,
    # Their Contact profiles are settled separately (merge_profiles).
    Contact => Kind.new(
      fields: %w[name employer],
      unique_by: { participants: %i[opportunity_id part], interview_contacts: %i[interview_id],
                   rejected_linkedin_urls: %i[linkedin_url], possible_matches: %i[linkedin_url] },
      keeps: "every email address, Participant and Interview",
      journal: Merge::Journal::Contacts
    )
  }.freeze

  # Who made a Merge, and why: the owner by hand, or the tracker on its own (AutomaticMerge) from
  # an Email. reason: one of MergeSuggestion::REASONS, for the Merge suggestion that marks two
  # Opportunities not the same once the Merge is undone.
  Origin = Data.define(:automatic, :email, :reason)
  BY_HAND = Origin.new(automatic: false, email: nil, reason: :merged_by_hand)

  attr_reader :kept, :other, :kind, :settled_profile

  # A merge of two records where the right one carries on: of two Opportunities, the one whose
  # Stage is furthest along, or the older one when neither is further; of two Companies, Agencies or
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
  # Contact's, on the confirm screen or from "This is already {other Contact}. Merge them?", or
  # that a paste naming it merged the two automatically (AutomaticContactMerge; contact profiles
  # spec, section 8). Only two Contacts have one.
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

  # The fields whose values differ, each with both values and the side the Merge takes. The Stage
  # is apart (stage_difference).
  def differences
    @differences ||= kind.fields.filter_map do |field|
      kept_value = kept.public_send(field)
      other_value = other.public_send(field)
      next if kept_value.presence == other_value.presence

      Difference.new(field:, kept_value:, other_value:, **settle(field, kept_value))
    end
  end

  # Two Opportunities' different Stages: the Merge takes the one furthest along, the kept side's on
  # a tie, and never makes a Suggested change of the other. Nil when the Stages are the same, or
  # for any other kind.
  def stage_difference
    return unless kept.is_a?(Opportunity) && kept.stage != other.stage

    @stage_difference ||= Difference.new(field: "stage", kept_value: kept.stage, other_value: other.stage,
                                         takes_other: self.class.progress(other) > self.class.progress(kept))
  end

  # What the one that carries on takes from the other, into fields of its own that are empty.
  def filled = differences.select(&:filled?)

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
  # two are the same; reason: one of MergeSuggestion::REASONS. renamed_to: the name the owner gave
  # the other, a Company or an Agency, which is the kept one's (OrganizationName#rename_by_hand!).
  # The kept one keeps its name, and the name typed stands for the other's old one, which the owner
  # has just replaced: it becomes the Suggested change, unless it reads exactly as the kept name.
  def merge_automatically!(email:, reason:, renamed_to: nil)
    perform(Origin.new(automatic: true, email:, reason:), renamed_to:)
  end

  # The associations whose rows move from the other record to the kept one with the rest.
  def moving_associations
    kept.class.reflect_on_all_associations(:has_many).reject do |reflection|
      reflection.through_reflection? || moved_separately?(reflection.name) || reflection.klass.in?([ Merge, MergeSuggestion ])
    end
  end

  private

  # Moves everything and records the Merge, then queues what its kind queues after a Merge
  # (Merge::Journal#queue_after_merge). Besides moving rows, two Contacts' Contact profiles become
  # one, and two Interviews of one Opportunity that are the same conversation become one. Each
  # conflict becomes a Suggested change from the Merge, so undoing it removes them.
  def perform(origin, renamed_to: nil)
    # Settled before anything moves: the Stage furthest along reads each side's own Stage changes.
    differences
    stage_difference
    merge = kept.transaction do
      journal = Merge::Journal.before(self, reason: origin.reason)
      move_associations
      merge_profiles if kept.is_a?(Contact)
      InterviewDuplicates.collapse!(kept) if kept.is_a?(Opportunity)
      move_locks if moved_separately?(:locked_fields)
      MergeSuggestion.reassign(from: other, to: kept)
      take_values
      finish_other
      Merge.create!(kept:, other:, automatic: origin.automatic, email: origin.email, journal: journal.after!.to_h)
           .tap { _1.suggest!(conflicts(renamed_to)) }
    end
    Merge::Journal.of(merge).queue_after_merge
    kept.reload
    merge
  end

  # The conflicts that become Suggested changes: after a rename, the name typed in place of the
  # other's name (merge_automatically!).
  def conflicts(renamed_to)
    return suggestions if renamed_to.nil?

    typed = Difference.new(field: "name", kept_value: kept.name, other_value: renamed_to, takes_other: false)
    suggestions.reject { _1.field == "name" } + (typed.kept_value == typed.other_value ? [] : [ typed ])
  end

  # Which side's value a field keeps: a Locked field's, the kept side's when both locked it;
  # otherwise the kept side's, unless it is empty.
  def settle(field, kept_value)
    kept_locked = locked?(kept, field)
    other_locked = locked?(other, field)
    return { takes_other: false, locked: true } if kept_locked
    return { takes_other: true, locked: true } if other_locked

    { takes_other: kept_value.blank? }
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
    kept_over_other = differences.reject(&:takes_other).map(&:field)
    (other.locked_field_names - kept.locked_field_names - kept_over_other).each do |field|
      kept.locked_fields.create!(field_name: field)
    end
    other.locked_fields.destroy_all
    kept.locked_fields.reset
  end

  # Kind fields are attributes; the Stage moves as a Stage change.
  def take_values
    differences.select(&:takes_other).each { kept.public_send("#{_1.field}=", _1.other_value) }
    kept.save!
    StageChanges.by_hand!(kept, stage_difference.other_value) if stage_difference&.takes_other
  end

  def finish_other
    other.class.where(merged_into_id: other.id).update_all(merged_into_id: kept.id)
    other.update!(merged_into: kept)
  end

  def moved_separately?(association)
    kind.moved_separately.include?(association)
  end
end
