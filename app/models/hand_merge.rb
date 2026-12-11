# The owner merging two duplicates by hand (release one spec, sections 3 and 12): two
# Opportunities, two Companies, two Agencies or two Contacts. The other record goes into the kept one, which
# takes the picked value of each field that differs. Nothing that hangs off either side is lost:
# every Email, Interview, Participant, Stage change and Follow-up moves to the kept record. Two
# Interviews that are the same conversation become one (see InterviewDuplicates).
#
# The merged-away record stays, pointing at the one it went into, so Emails that still reach an
# Opportunity find their way and Undo can bring any of them back. Every Merge, this one or an
# AutomaticMerge, is recorded as a Merge with the journal of what moved
# (docs/adr/0004-every-merge-automatic-and-undoable.md).
class HandMerge
  class NotMergeable < StandardError; end

  # preferred: the side a merge takes unless the owner picks, where the field has its own rule.
  # fixed_reason: why the owner doesn't pick, in the owner's words, for a field whose preferred side
  # is always taken; nil when the owner picks.
  Difference = Data.define(:field, :kept_value, :other_value, :preferred, :fixed_reason) do
    def initialize(field:, kept_value:, other_value:, preferred: nil, fixed_reason: nil)
      super
    end

    # Whether the owner picks between the two values. Not for an Opportunity's Stage, where the
    # furthest along is always kept, nor for a Contact profile the owner settled before merging.
    def pickable? = fixed_reason.nil?

    # Which side's value a merge takes unless the owner picks: the preferred side if the field has
    # one, otherwise the kept one, unless it is blank.
    def default_pick
      return preferred if preferred

      kept_value.blank? && other_value.present? ? "other" : "kept"
    end
  end

  # How each kind of record merges: the one list of the kinds that merge, and so of the kinds a
  # Merge suggestion names (MergeSuggestion) and a Merge records (Merge::Journal.for).
  # fields: what the owner picks between, in the order the picker shows them; association
  # names stand for the record they point at.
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

  # Companies and Agencies merge alike. ADR 0004's slice M3
  # (https://github.com/rclark72/interview-tracker/issues/200) adds an Agency's other ways in; slice
  # M7 first needed them for "Merge…" on a Merge suggestion of two Agencies.
  ORGANIZATION = Kind.new(fields: %w[name], keeps: "every Opportunity, Contact and email domain")

  KINDS = {
    Opportunity => Kind.new(
      fields: [ "stage", "company", "agency", *Opportunity::HAND_EDITABLE_FIELDS, "notes" ],
      unique_by: { participants: %i[contact_id part], opportunity_emails: %i[email_id] },
      moved_separately: %i[locked_fields],
      keeps: "every Email, Interview, Participant, Stage change and Follow-up",
      journal: Merge::Journal::Opportunities
    ),
    Company => ORGANIZATION.with(journal: Merge::Journal::Companies),
    Agency => ORGANIZATION,
    # Their Contact profiles are picked between separately (profile_difference).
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

  # settled_profile: a Contact profile of one of two Contacts that the owner already said is the
  # merged Contact's ("This is already {other Contact}. Merge them?", contact profiles spec,
  # section 8), so it is kept with no choice. Only two Contacts have one.
  def initialize(kept, other, settled_profile: nil)
    raise NotMergeable, "only two records of one kind merge" unless kept.class == other.class && KINDS.key?(kept.class)
    raise NotMergeable, "a record cannot merge with itself" if kept == other
    raise ArgumentError, "only two Contacts have a Contact profile settled" if settled_profile && !kept.is_a?(Contact)

    @kept = kept
    @other = other
    @kind = KINDS.fetch(kept.class)
    @settled_profile = settled_profile
    raise NotMergeable, "already merged" if kept.merged_into_id || other.merged_into_id
  end

  # The fields whose values differ, each with both values.
  def differences
    @differences ||= kind.fields.filter_map do |field|
      kept_value = kept.public_send(field)
      other_value = other.public_send(field)
      next if kept_value.presence == other_value.presence

      next stage_difference(kept_value, other_value) if field == "stage"

      Difference.new(field:, kept_value:, other_value:)
    end + [ profile_difference ].compact
  end

  # picks: field => "kept" or "other". A field left out, or one that is not pickable, takes its
  # default pick. Returns the Merge. ADR 0004 drops the picks; they stay until slice M2
  # (https://github.com/rclark72/interview-tracker/issues/199) replaces the picker.
  def merge!(picks = {}) = perform(picks, BY_HAND)

  # The same, made by the tracker on its own (AutomaticMerge). email: the Email that showed the
  # two are the same; reason: one of MergeSuggestion::REASONS.
  def merge_automatically!(picks, email:, reason:)
    perform(picks, Origin.new(automatic: true, email:, reason:))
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
  # one, and two Interviews of one Opportunity that are the same conversation become one.
  def perform(picks, origin)
    from_other = differences.select do |difference|
      pick = difference.pickable? ? picks.fetch(difference.field, difference.default_pick) : difference.default_pick
      pick.to_s == "other"
    end

    merge = kept.transaction do
      journal = Merge::Journal.before(self, reason: origin.reason)
      move_associations
      merge_profiles(from_other) if kept.is_a?(Contact)
      InterviewDuplicates.collapse!(kept) if kept.is_a?(Opportunity)
      move_locks(from_other) if moved_separately?(:locked_fields)
      MergeSuggestion.reassign(from: other, to: kept)
      take_values(from_other)
      finish_other
      Merge.create!(kept:, other:, automatic: origin.automatic, email: origin.email, journal: journal.after!.to_h)
    end
    Merge::Journal.of(merge).queue_after_merge
    kept.reload
    merge
  end

  def stage_difference(kept_value, other_value)
    Difference.new(field: "stage", kept_value:, other_value:, preferred: furthest_stage,
                   fixed_reason: "the furthest along, always kept")
  end

  # "LinkedIn profile" (contact profiles spec, section 8): a choice when both Contacts have a
  # Contact profile, the kept side's by default, unless only one of them is confirmed, which is
  # then kept as the only one is (ContactProfile.merge!). The side the owner settled is kept with
  # no choice.
  def profile_difference
    return unless kept.is_a?(Contact) && kept.profile && other.profile

    profiles = { "kept" => kept.profile, "other" => other.profile }
    if (settled = profiles.key(@settled_profile))
      Difference.new(field: "profile", kept_value: kept.profile, other_value: other.profile, preferred: settled,
                     fixed_reason: "the one you confirmed")
    elsif kept.profile.confirmed? == other.profile.confirmed?
      Difference.new(field: "profile", kept_value: kept.profile, other_value: other.profile)
    end
  end

  # The two Contacts' Contact profiles become one, the one picked, if they were a choice
  # (ContactProfile.merge!); then their Possible matches and searches (LinkedinSearch.merged!).
  def merge_profiles(from_other)
    difference = differences.find { _1.field == "profile" }
    picked = (from_other.include?(difference) ? difference.other_value : difference.kept_value) if difference
    ContactProfile.merge!(kept, other, picked:)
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
  # on a field whose values differ and whose kept value was picked.
  def move_locks(from_other)
    kept_over_other = differences.map(&:field) - from_other.map(&:field)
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

  def take_values(from_other)
    # Kind fields are attributes, the Stage aside; the Contact profile is not one (merge_profiles).
    from_other.each do |difference|
      next if difference.field == "stage" || kind.fields.exclude?(difference.field)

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
