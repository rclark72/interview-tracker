# A Merge of two Opportunities: also which Interviews were folded into one, where the Stage and the
# locks went, and the other side's Merge suggestions, so Undo can put them back.
class Merge::Journal::Opportunities < Merge::Journal
  private

  def record_kind_before
    @data["interviews"] = interviews(@kept, "kept") + interviews(@other, "other")
    @data["kept_stage"] = @kept.stage
    @data["kept_locks"] = @kept.locked_field_names
    @data["other_locks"] = @other.locked_field_names
    @data["suggestions"] = MergeSuggestion.involving(@other).map { _1.attributes.slice(*%w[id opportunity_id other_opportunity_id reason email_id state]) }
  end

  # Which Interviews were folded away, and where the Stage and the locks went.
  def record_kind_after
    existing = Interview.where(id: @data["interviews"].map { _1["id"] }).pluck(:id)
    @data["interviews"] = @data["interviews"].reject { existing.include?(_1["id"]) }
    @data["stage"] = [ @data.delete("kept_stage"), @kept.stage ]
    @data["locks_added"] = @kept.locked_field_names - @data.delete("kept_locks")
  end

  def restore_kind
    restore_folded_interviews
    restore_stage
    restore_locks
    restore_suggestions
  end

  def interviews(opportunity, side)
    opportunity.interviews.includes(:interview_contacts).map do |interview|
      interview.attributes.except("opportunity_id", "created_at", "updated_at")
               .merge("side" => side, "contact_ids" => interview.interview_contacts.map(&:contact_id))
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

  def restore_stage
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
    @data["suggestions"].each do |attributes|
      ids = attributes.values_at("opportunity_id", "other_opportunity_id")
      next if ids.sort == [ @kept.id, @other.id ].sort

      clash = MergeSuggestion.of_pair(*ids).where.not(id: attributes["id"])
      next if clash.exists? || Opportunity.where(id: ids).count < 2

      MergeSuggestion.find_or_initialize_by(id: attributes["id"]).update!(attributes.except("id"))
    end

    suggestion = MergeSuggestion.of_pair(@kept.id, @other.id).first_or_initialize
    suggestion.reason ||= MergeSuggestion::REASONS.fetch(@data["reason"].to_sym)
    suggestion.update!(state: :not_same)
  end
end
