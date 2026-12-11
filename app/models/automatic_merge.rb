# Two Opportunities the tracker merged on its own because it was sure they are the same
# (docs/adr/0002-automatic-merges.md). It is sure only when:
# - an Email revealed the Company of one, that Company has no other live Opportunity than the two,
#   and their Role titles are similar or either is blank; or
# - the two are at one Company, with the same Agency or none, and either the same Role title, or
#   no other live Opportunity there and no Role title on one of them (a blank title can't be told
#   apart, and an applicant tracking system's receipt often names none).
# Never for a pair the owner called not the same, nor when both sides locked a field with
# different values. Anything less sure stays a Merge suggestion.
#
# The merge is a HandMerge with the default picks, except that a Locked field keeps the owner's
# value. It leaves a Flag, and the journal of what it moved, so that undoing the Flag splits the
# two apart again: the merged-away Opportunity gets back what it had, anything that arrived since
# stays on the kept one, and the pair is marked not the same so it is never merged again.
class AutomaticMerge < ApplicationRecord
  STATES = { merged: "merged", undone: "undone" }.freeze

  belongs_to :kept_opportunity, class_name: "Opportunity"
  belongs_to :other_opportunity, class_name: "Opportunity"
  belongs_to :email, optional: true
  has_many :flags, as: :record, dependent: :destroy

  enum :state, STATES, validate: true

  # Merges the two when sure, returning the AutomaticMerge, else nil. revealed: an Email has just
  # revealed the Company of one of them.
  def self.merge_if_sure!(first, second, revealed:, email: nil)
    return unless sure?(first, second, revealed:)

    hand = HandMerge.between(first, second)
    transaction do
      journal = Journal.before(hand, reason: revealed ? :revealed_company : :similar_role)
      hand.merge!(picks(hand))
      journal.after!
      create!(kept_opportunity: hand.kept, other_opportunity: hand.other, email:, journal: journal.to_h).tap do |merge|
        Flag.create!(record: merge, change_kind: :merged, reason: :automatic_merge, email:)
      end
    end
  end

  def self.sure?(first, second, revealed:)
    return false if first.id == second.id || !live?(first) || !live?(second)
    return false if first.company_id.nil? || first.company_id != second.company_id
    return false if MergeSuggestion.not_same.exists?(opportunity_id: [ first.id, second.id ].min,
                                                     other_opportunity_id: [ first.id, second.id ].max)
    return false if locked_conflict?(first, second)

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

  # Both sides locked a field and hold different values in it: only the owner can pick.
  def self.locked_conflict?(first, second)
    (first.locked_field_names & second.locked_field_names).any? { first[_1].presence != second[_1].presence }
  end

  # The default picks, except that a field locked on one side only keeps that side's value.
  def self.picks(hand)
    hand.differences.select(&:pickable?).each_with_object({}) do |difference, picks|
      field = difference.field
      if hand.kept.locked_field?(field)
        picks[field] = "kept"
      elsif hand.other.locked_field?(field)
        picks[field] = "other"
      end
    end
  end

  # Checks each open Merge suggestion once against the rules, and merges the pairs it is sure of.
  def self.sweep_open_suggestions!
    MergeSuggestion.open.order(:id).pluck(:id).each do |id|
      suggestion = MergeSuggestion.open.find_by(id:)
      next unless suggestion

      revealed = suggestion.reason == MergeSuggestion::REASONS[:revealed_company]
      merge_if_sure!(suggestion.opportunity, suggestion.other_opportunity, revealed:, email: suggestion.email)
    end
  end

  # Undoes the merge. Refused once the kept Opportunity has itself been merged away.
  def split!
    raise Flag::CannotUndo, "it was already undone" if undone?

    kept = kept_opportunity
    other = other_opportunity
    raise Flag::CannotUndo, "#{kept.display_name} has been merged into another Opportunity since" if kept.merged_into_id

    transaction do
      Journal.new(kept, other, journal).split!
      update!(state: :undone)
    end
  end

  # What a merge moved, kept as plain data so the merge can be split apart again.
  class Journal
    FIELDS_LEFT_ALONE = %w[id stage merged_into_id created_at updated_at].freeze

    def self.before(hand, reason:)
      new(hand.kept, hand.other, {}).tap { _1.record_before(hand, reason:) }
    end

    def initialize(kept, other, data)
      @kept = kept
      @other = other
      @data = data.deep_stringify_keys
    end

    def to_h
      @data
    end

    def record_before(hand, reason:)
      @data["reason"] = reason.to_s
      @data["rows"] = hand.moving_associations.to_h do |reflection|
        [ reflection.name.to_s, @other.association(reflection.name).scope.unscope(:order).pluck(:id) ]
      end
      @data["unique"] = HandMerge::KINDS.fetch(Opportunity).unique_by.to_h do |name, columns|
        [ name.to_s, @other.association(name).scope.unscope(:order).pluck(*columns).map { Array(_1) } ]
      end
      @data["interviews"] = interviews(@kept, "kept") + interviews(@other, "other")
      @data["kept_attributes"] = @kept.attributes.except(*FIELDS_LEFT_ALONE)
      @data["kept_stage"] = @kept.stage
      @data["kept_locks"] = @kept.locked_field_names
      @data["other_locks"] = @other.locked_field_names
      @data["suggestions"] = MergeSuggestion.involving(@other).map { _1.attributes.slice(*%w[id opportunity_id other_opportunity_id reason email_id state]) }
      @data["pointers"] = Opportunity.where(merged_into_id: @other.id).pluck(:id)
    end

    # After the merge: which Interviews were folded away, and what the kept side's fields became.
    def after!
      @kept.reload
      existing = Interview.where(id: @data["interviews"].map { _1["id"] }).pluck(:id)
      @data["interviews"] = @data["interviews"].reject { existing.include?(_1["id"]) }
      before = @data.delete("kept_attributes")
      @data["fields"] = before.filter_map do |column, value|
        [ column, value, @kept[column] ] unless value.to_s == @kept[column].to_s
      end
      @data["stage"] = [ @data.delete("kept_stage"), @kept.stage ]
      @data["locks_added"] = @kept.locked_field_names - @data.delete("kept_locks")
    end

    def split!
      @other.update!(merged_into: nil)
      Opportunity.where(id: @data["pointers"]).update_all(merged_into_id: @other.id)
      move_rows_back
      restore_folded_interviews
      restore_kept_fields
      restore_locks
      restore_suggestions
      @kept.reload
      @other.reload
    end

    private

    def interviews(opportunity, side)
      opportunity.interviews.includes(:interview_contacts).map do |interview|
        interview.attributes.except("opportunity_id", "created_at", "updated_at")
                 .merge("side" => side, "contact_ids" => interview.interview_contacts.map(&:contact_id))
      end
    end

    # The other side's rows that are still on the kept one go back; rows dropped as duplicates of
    # the kept side's are made again.
    def move_rows_back
      @data["rows"].each do |name, ids|
        reflection = Opportunity.reflect_on_association(name.to_sym)
        rows = reflection.klass.where(id: ids, reflection.foreign_key => @kept.id)
        rows = rows.where(reflection.type => "Opportunity") if reflection.type
        rows.update_all(reflection.foreign_key => @other.id)
      end
      @data["unique"].each do |name, tuples|
        columns = HandMerge::KINDS.fetch(Opportunity).unique_by.fetch(name.to_sym)
        tuples.each { |values| @other.association(name).scope.find_or_create_by!(columns.zip(values).to_h) }
      end
    end

    # Interviews folded into one on the other side come back as they were before the merge. Putting
    # their Contacts back on them writes each a fresh Interviewer brief while it is proposed or
    # scheduled (InterviewContact, InterviewerBriefs.put_on; contact profiles spec, section 8).
    def restore_folded_interviews
      @data["interviews"].each do |attributes|
        owner = attributes["side"] == "other" ? @other : @kept
        interview = owner.interviews.create!(attributes.except("id", "side", "contact_ids"))
        Contact.where(id: attributes["contact_ids"]).find_each { interview.interview_contacts.create!(contact: _1) }
      end
    end

    # A field the merge took from the other side goes back, unless it has changed since.
    def restore_kept_fields
      @data["fields"].each do |column, before, after|
        @kept[column] = before if @kept[column].to_s == after.to_s
      end
      @kept.save! if @kept.changed?
      before, after = @data["stage"]
      StageChanges.by_hand!(@kept, before) if before != after && @kept.stage == after
    end

    def restore_locks
      @kept.locked_fields.where(field_name: @data["locks_added"]).destroy_all
      @data["other_locks"].each { @other.locked_fields.find_or_create_by!(field_name: _1) }
      @kept.locked_fields.reset
      @other.locked_fields.reset
    end

    # The other side's Merge suggestions with third Opportunities come back to it, and the pair
    # itself is recorded as not the same.
    def restore_suggestions
      pair = [ @kept.id, @other.id ].sort
      @data["suggestions"].each do |attributes|
        ids = attributes.values_at("opportunity_id", "other_opportunity_id").sort
        next if ids == pair

        clash = MergeSuggestion.where(opportunity_id: ids.first, other_opportunity_id: ids.last).where.not(id: attributes["id"])
        next if clash.exists? || Opportunity.where(id: ids).count < 2

        suggestion = MergeSuggestion.find_or_initialize_by(id: attributes["id"])
        suggestion.update!(attributes.except("id"))
      end

      suggestion = MergeSuggestion.find_or_initialize_by(opportunity_id: pair.first, other_opportunity_id: pair.last)
      suggestion.reason ||= MergeSuggestion::REASONS.fetch(@data["reason"].to_sym)
      suggestion.update!(state: :not_same)
    end
  end
end
