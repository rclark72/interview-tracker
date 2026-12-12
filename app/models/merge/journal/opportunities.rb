# A Merge of two Opportunities, both ways. As they merge, Interviews that are the same conversation
# fold into one (InterviewDuplicates) and the other side's locks move over; Undo splits those folds
# with InterviewDuplicates' own undo, before the other side's rows go back, so each folded Interview
# comes back with its own id, Contacts, Flags, Follow-ups and briefs, and the kept one loses what
# it took. The Stage and the locks go back too.
class Merge::Journal::Opportunities < Merge::Journal
  def merge_kind!(hand)
    fold_interviews
    move_locks(kept_over_other: hand.differences.reject(&:takes_other).map(&:field))
  end

  private

  def record_kind_before
    @data["kept_stage"] = @kept.stage
    @data["kept_locks"] = @kept.locked_field_names
    @data["other_locks"] = @other.locked_field_names
  end

  # Where the Stage and the locks went.
  def record_kind_after
    @data["stage"] = [ @data.delete("kept_stage"), @kept.stage ]
    @data["locks_added"] = @kept.locked_field_names - @data.delete("kept_locks")
  end

  def fold_interviews
    duplicates = InterviewDuplicates.new(@kept)
    duplicates.collapse!
    @data["folds"] = duplicates.folds
  end

  # No lock is lost: the kept side keeps its own locks and takes each of the other side's, except
  # on a field whose values differ and where the kept side's value stays.
  def move_locks(kept_over_other:)
    (@other.locked_field_names - @kept.locked_field_names - kept_over_other).each do |field|
      @kept.locked_fields.create!(field_name: field)
    end
    @other.locked_fields.destroy_all
    @kept.locked_fields.reset
  end

  # While every Interview is still on the kept side, as each fold was made.
  def unmerge_kind
    InterviewDuplicates.unfold!(@data["folds"]) if @data.key?("folds")
  end

  def restore_kind
    restore_snapshot_interviews if @data.key?("interviews")
    restore_stage
    restore_locks
  end

  # Merges recorded before folds were kept as InterviewDuplicates gives them kept only a copy of
  # each Interview folded away, which comes back as it was before the merge, with a new id. Putting
  # their Contacts back on them writes each a fresh Interviewer brief while it is proposed or
  # scheduled (InterviewContact, InterviewerBriefs.put_on; contact profiles spec, section 8).
  def restore_snapshot_interviews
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
