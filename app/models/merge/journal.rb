# What a Merge moved, kept as plain data so the Merge can be undone. Written by HandMerge around
# every Merge: before records the other side's rows and the kept side's fields, after records
# what the kept side's fields became.
class Merge::Journal
  FIELDS_LEFT_ALONE = %w[id stage merged_into_id created_at updated_at].freeze
  ROW_COLUMNS_LEFT_ALONE = %w[id created_at updated_at].freeze

  def self.before(hand, reason: nil)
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

  # reason: why the two were merged, one of MergeSuggestion::REASONS, for the Merge suggestion
  # that marks two Opportunities not the same once undone.
  def record_before(hand, reason:)
    @data["reason"] = (reason || :merged_by_hand).to_s
    @data["rows"] = hand.moving_associations.to_h do |reflection|
      [ reflection.name.to_s, @other.association(reflection.name).scope.unscope(:order).pluck(:id) ]
    end
    # Rows a Merge may drop as the same as one on the kept side, whole, so they can be made again.
    @data["unique"] = hand.kind.unique_by.to_h do |name, _columns|
      reflection = @other.class.reflect_on_association(name)
      rows = @other.association(name).scope.unscope(:order).map do |row|
        row.attributes.except(*ROW_COLUMNS_LEFT_ALONE, reflection.foreign_key)
      end
      [ name.to_s, rows ]
    end
    @data["kept_attributes"] = @kept.attributes.except(*FIELDS_LEFT_ALONE)
    @data["pointers"] = @kept.class.where(merged_into_id: @other.id).pluck(:id)
    case @kept
    when Opportunity then record_opportunities_before
    when Contact then record_contacts_before
    end
  end

  # After the Merge: what the kept side's fields became, and what else changed on it. Read afresh,
  # leaving the merge's own copy as it is, so its callbacks still see what changed on commit.
  def after!
    @kept = @kept.class.find(@kept.id)
    before = @data.delete("kept_attributes")
    @data["fields"] = before.filter_map do |column, value|
      [ column, value, @kept[column] ] unless value.to_s == @kept[column].to_s
    end
    case @kept
    when Opportunity then record_opportunities_after
    when Contact then record_contacts_after
    end
    self
  end

  # The other side's rows go back first: a Contact is valid only with a name or an address.
  def split!
    move_rows_back
    @other.update!(merged_into: nil)
    @kept.class.where(id: @data["pointers"]).update_all(merged_into_id: @other.id)
    restore_kept_fields
    case @kept
    when Opportunity
      restore_folded_interviews
      restore_stage
      restore_locks
      restore_suggestions
    when Contact then restore_profile
    end
    @kept.reload
    @other.reload
  end

  private

  def record_opportunities_before
    @data["interviews"] = interviews(@kept, "kept") + interviews(@other, "other")
    @data["kept_stage"] = @kept.stage
    @data["kept_locks"] = @kept.locked_field_names
    @data["other_locks"] = @other.locked_field_names
    @data["suggestions"] = MergeSuggestion.involving(@other).map { _1.attributes.slice(*%w[id opportunity_id other_opportunity_id reason email_id state]) }
  end

  # Which Interviews were folded away, and where the Stage and the locks went.
  def record_opportunities_after
    existing = Interview.where(id: @data["interviews"].map { _1["id"] }).pluck(:id)
    @data["interviews"] = @data["interviews"].reject { existing.include?(_1["id"]) }
    @data["stage"] = [ @data.delete("kept_stage"), @kept.stage ]
    @data["locks_added"] = @kept.locked_field_names - @data.delete("kept_locks")
  end

  def record_contacts_before
    @data["other_profile_id"] = ContactProfile.where(contact_id: @other.id).pick(:id)
    @data["other_search_id"] = LinkedinSearch.where(contact_id: @other.id).pick(:id)
    @data["kept_rejected"] = @kept.rejected_linkedin_urls.pluck(:linkedin_url)
  end

  # The URLs the Merge itself said are not the kept Contact: a Contact profile thrown away.
  def record_contacts_after
    other_rejected = @data["unique"].fetch("rejected_linkedin_urls", []).map { _1["linkedin_url"] }
    @data["rejected_added"] = @kept.rejected_linkedin_urls.pluck(:linkedin_url) - @data.delete("kept_rejected") - other_rejected
  end

  def interviews(opportunity, side)
    opportunity.interviews.includes(:interview_contacts).map do |interview|
      interview.attributes.except("opportunity_id", "created_at", "updated_at")
               .merge("side" => side, "contact_ids" => interview.interview_contacts.map(&:contact_id))
    end
  end

  # The other side's rows that are still on the kept one go back; rows dropped as the same as one
  # on the kept side are made again.
  def move_rows_back
    @data["rows"].each do |name, ids|
      reflection = @kept.class.reflect_on_association(name.to_sym)
      rows = reflection.klass.where(id: ids, reflection.foreign_key => @kept.id)
      rows = rows.where(reflection.type => @kept.class.polymorphic_name) if reflection.type
      rows.update_all(reflection.foreign_key => @other.id)
      @other.association(name.to_sym).reset
    end
    unique_by = HandMerge::KINDS.fetch(@kept.class).unique_by
    @data["unique"].each do |name, rows|
      columns = unique_by.fetch(name.to_sym).map(&:to_s)
      rows.each do |row|
        # Automatic merges recorded before every Merge was kept only the columns that tell rows apart.
        row = columns.zip(row).to_h unless row.is_a?(Hash)
        scope = @other.association(name.to_sym).scope
        scope.find_by(row.slice(*columns)) || scope.create!(row)
      end
    end
  end

  # A field the Merge took from the other side goes back, unless it has changed since.
  def restore_kept_fields
    @data["fields"].each do |column, before, after|
      @kept[column] = before if @kept[column].to_s == after.to_s
    end
    @kept.save! if @kept.changed?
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

  # The other Contact's Contact profile and search go back to them if the Merge gave them to the
  # kept one, and the kept one no longer rejects a URL only because the Merge threw that Contact
  # profile away. A Contact profile thrown away stays gone, Interviewer briefs and all.
  def restore_profile
    ContactProfile.where(id: @data["other_profile_id"], contact_id: @kept.id).update_all(contact_id: @other.id)
    LinkedinSearch.where(id: @data["other_search_id"], contact_id: @kept.id).update_all(contact_id: @other.id)
    @kept.rejected_linkedin_urls.where(linkedin_url: @data["rejected_added"]).destroy_all
    [ @kept, @other ].each { _1.association(:profile).reset }
  end
end
