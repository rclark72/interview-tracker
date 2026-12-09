# The owner merging two duplicates by hand (release one spec, sections 3 and 12): two
# Opportunities, two Companies or two Contacts. The other record goes into the kept one, which
# takes the picked value of each field that differs. Nothing that hangs off either side is lost:
# every Email, Interview, Participant, Stage change and Follow-up moves to the kept record. Two
# Interviews that are the same conversation become one (see InterviewDuplicates).
#
# A merged-away Opportunity stays, pointing at the one it went into, so Emails that still reach
# it find their way. A merged-away Company or Contact is deleted once emptied.
class HandMerge
  class NotMergeable < StandardError; end

  # preferred: the side a merge takes unless the owner picks, where the field has its own rule.
  # settled: the preferred side was settled before the picker opened, so the owner doesn't pick.
  Difference = Data.define(:field, :kept_value, :other_value, :preferred, :settled) do
    def initialize(field:, kept_value:, other_value:, preferred: nil, settled: false)
      super
    end

    # Whether the owner picks between the two values. An Opportunity's Stage is never picked: the
    # furthest along is always kept. Nor is a Contact profile the owner settled before merging.
    def pickable?
      field != "stage" && !settled
    end

    # Which side's value a merge takes unless the owner picks: the preferred side if the field has
    # one, otherwise the kept one, unless it is blank.
    def default_pick
      return preferred if preferred

      kept_value.blank? && other_value.present? ? "other" : "kept"
    end
  end

  # fields: what the owner picks between, in the order the picker shows them; association
  # names stand for the record they point at.
  # unique_by: rows that already exist on the kept side under these columns are the same row,
  # so the other side's copy is dropped rather than moved.
  # moved_separately: associations moved by their own step below, not with the rest.
  # leaves_pointer: whether the merged-away record stays, pointing at the kept one, rather than
  # being deleted.
  # keeps: what a merge keeps from both sides, in the owner's words.
  Kind = Data.define(:fields, :unique_by, :moved_separately, :leaves_pointer, :keeps)

  KINDS = {
    Opportunity => Kind.new(
      fields: [ "stage", "company", "agency", *Opportunity::HAND_EDITABLE_FIELDS, "notes" ],
      unique_by: { participants: %i[contact_id part], opportunity_emails: %i[email_id] },
      moved_separately: %i[locked_fields merge_suggestions merge_suggestions_as_other automatic_merges_kept
                           automatic_merges_away],
      leaves_pointer: true,
      keeps: "every Email, Interview, Participant, Stage change and Follow-up"
    ),
    Company => Kind.new(
      fields: %w[name], unique_by: {}, moved_separately: [], leaves_pointer: false,
      keeps: "every Opportunity, Contact and email domain"
    ),
    # Their Contact profiles are picked between separately (profile_difference).
    Contact => Kind.new(
      fields: %w[name employer],
      unique_by: { participants: %i[opportunity_id part], interview_contacts: %i[interview_id],
                   rejected_linkedin_urls: %i[linkedin_url], possible_matches: %i[linkedin_url] },
      moved_separately: [], leaves_pointer: false,
      keeps: "every email address, Participant and Interview"
    )
  }.freeze

  attr_reader :kept, :other, :kind

  # A merge of two records where the right one carries on: of two Opportunities, the one whose
  # Stage is furthest along, or the older one when neither is further; of two Companies or two
  # Contacts, the first.
  def self.between(first, second, **)
    return new(first, second, **) unless first.is_a?(Opportunity) && second.is_a?(Opportunity)

    new(*[ first, second ].sort_by { |opportunity| [ -progress(opportunity), opportunity.id ] })
  end

  def self.progress(opportunity)
    Stage.progress(opportunity.stage, before_ghosted: StageChanges.before_ghosted(opportunity))
  end

  # settled_profile: a Contact profile of one of two Contacts that the owner already said is the
  # merged Contact's ("This is already {other Contact}. Merge them?", contact profiles spec,
  # section 8), so it is kept with no choice.
  def initialize(kept, other, settled_profile: nil)
    raise NotMergeable, "only two records of one kind merge" unless kept.class == other.class && KINDS.key?(kept.class)
    raise NotMergeable, "a record cannot merge with itself" if kept == other

    @kept = kept
    @other = other
    @kind = KINDS.fetch(kept.class)
    @settled_profile = settled_profile
    raise NotMergeable, "already merged" if kind.leaves_pointer && (kept.merged_into_id || other.merged_into_id)
  end

  # The fields whose values differ, each with both values.
  def differences
    @differences ||= kind.fields.filter_map do |field|
      kept_value = kept.public_send(field)
      other_value = other.public_send(field)
      next if kept_value.presence == other_value.presence

      Difference.new(field:, kept_value:, other_value:, preferred: (furthest_stage if field == "stage"))
    end + [ profile_difference ].compact
  end

  # picks: field => "kept" or "other". A field left out, or one that is not pickable, takes its
  # default pick. Returns the kept record.
  def merge!(picks = {})
    from_other = differences.select do |difference|
      pick = difference.pickable? ? picks.fetch(difference.field, difference.default_pick) : difference.default_pick
      pick.to_s == "other"
    end

    moving_contacts = other.contacts.ids if kept.is_a?(Company)
    kept.transaction do
      move_associations
      merge_profiles(from_other) if kept.is_a?(Contact)
      LinkedinSearch.merged!(kept, other) if kept.is_a?(Contact)
      InterviewDuplicates.collapse!(kept) if kept.is_a?(Opportunity)
      move_locks(from_other) if moved_separately?(:locked_fields)
      MergeSuggestion.reassign(from: other, to: kept) if moved_separately?(:merge_suggestions)
      take_values(from_other)
      finish_other
    end
    # The merged Contact's proposed and scheduled Interviews get fresh briefs from the Contact
    # profile kept (contact profiles spec, section 8), unless its web findings are still being
    # looked up, which writes them once they land.
    profile = ContactProfile.find_by(contact_id: kept.id) if kept.is_a?(Contact)
    profile.write_briefs_later if profile && !profile.web_findings_looking_up?
    # The merged Company may now have other domains, so its Company profile is looked up again.
    kept.look_up_profile_later if kept.is_a?(Company)
    # A Company merge isn't a Company change: no Contact is searched again, but one the kept
    # Company's LinkedIn page makes due a search is searched as usual (contact profiles spec,
    # section 4).
    Contact.where(id: moving_contacts).find_each { LinkedinSearch.start_if_due(_1) } if moving_contacts
    kept.reload
  end

  # The associations whose rows move from the other record to the kept one with the rest.
  def moving_associations
    kept.class.reflect_on_all_associations(:has_many).reject do |reflection|
      reflection.through_reflection? || moved_separately?(reflection.name)
    end
  end

  private

  # "LinkedIn profile" (contact profiles spec, section 8): a choice only when both Contacts have a
  # Contact profile, the kept side's by default, or the side the owner settled. With only one, that
  # one is kept.
  def profile_difference
    return unless kept.is_a?(Contact) && kept.profile && other.profile

    settled = [ kept.profile, other.profile ].include?(@settled_profile)
    preferred = other.profile == @settled_profile ? "other" : "kept"
    Difference.new(field: "profile", kept_value: kept.profile, other_value: other.profile, preferred:, settled:)
  end

  # Two Contacts' Contact profiles become one (contact profiles spec, section 8): the one picked, or
  # the only one, goes to the kept Contact. The one not picked is deleted, with every Interviewer
  # brief built from it, and its URL remembered as Not them for the merged Contact. The URL kept is
  # never one it rejects.
  def merge_profiles(from_other)
    profiles = ContactProfile.where(contact_id: [ kept.id, other.id ]).index_by(&:contact_id)
    picked_other = from_other.any? { _1.field == "profile" } || profiles[kept.id].nil?
    picked, dropped = profiles.values_at(*(picked_other ? [ other.id, kept.id ] : [ kept.id, other.id ]))
    if dropped
      kept.rejected_linkedin_urls.find_or_create_by!(linkedin_url: dropped.linkedin_url)
      dropped.destroy!
    end
    picked&.update!(contact: kept)
    kept.rejected_linkedin_urls.where(linkedin_url: picked.linkedin_url).delete_all if picked
    kept.association(:profile).reset
    other.association(:profile).reset
  end

  def move_associations
    moving_associations.each do |reflection|
      moving = other.association(reflection.name).scope.unscope(:order)
      if (columns = kind.unique_by[reflection.name])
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

  # The side whose Stage is furthest along; the kept side on a tie.
  def furthest_stage
    self.class.progress(other) > self.class.progress(kept) ? "other" : "kept"
  end

  def take_values(from_other)
    from_other.each do |difference|
      next if %w[stage profile].include?(difference.field)

      kept.public_send("#{difference.field}=", difference.other_value)
    end
    kept.save!
    stage = from_other.find { _1.field == "stage" }
    StageChanges.by_hand!(kept, stage.other_value) if stage
  end

  def finish_other
    if kind.leaves_pointer
      other.class.where(merged_into_id: other.id).update_all(merged_into_id: kept.id)
      other.update!(merged_into: kept)
    else
      other.reload.destroy!
    end
  end

  def moved_separately?(association)
    kind.moved_separately.include?(association)
  end
end
