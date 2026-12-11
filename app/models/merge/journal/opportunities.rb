# A Merge of two Opportunities: also which Interviews were folded into one, and where the Stage and
# the locks went, so Undo can put them back.
class Merge::Journal::Opportunities < Merge::Journal
  private

  def record_kind_before
    @data["interviews"] = interviews(@kept, "kept") + interviews(@other, "other")
    @data["kept_stage"] = @kept.stage
    @data["kept_locks"] = @kept.locked_field_names
    @data["other_locks"] = @other.locked_field_names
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
end
