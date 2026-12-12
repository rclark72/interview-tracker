# What a Merge moved, kept as plain data so the Merge can be undone. Written by HandMerge around
# every Merge: before records the other side's rows and the kept side's fields, after records
# what the kept side's fields became.
#
# A kind of record with more to do than move rows has its own subclass (HandMerge::Kind#journal),
# and that subclass holds both directions of it, so what a Merge of the kind does and how Undo
# puts it back are read, changed and tested together: merge_kind! does it as the two merge,
# unmerge_kind undoes it before the rows go back and restore_kind after, follow_on! makes the
# Merges this one leaves surely the same, and the queue_after_ steps queue what follows once the
# two are merged or apart again. Agencies have nothing more, so theirs is this one.
class Merge::Journal
  FIELDS_LEFT_ALONE = %w[id stage merged_into_id created_at updated_at].freeze
  ROW_COLUMNS_LEFT_ALONE = %w[id created_at updated_at].freeze
  SUGGESTION_COLUMNS = %w[id record_type record_id other_record_type other_record_id reason email_id state].freeze

  def self.for(kept, other, data = {}) = HandMerge::KINDS.fetch(kept.class).journal.new(kept, other, data)

  # The journal a Merge keeps.
  def self.of(merge) = self.for(merge.kept, merge.other, merge.journal)

  # reason: why the two were merged, as HandMerge::Origin has it.
  def self.before(hand, reason:) = self.for(hand.kept, hand.other).tap { _1.record_before(hand, reason:) }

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
    @data["suggestions"] = MergeSuggestion.involving(@other).map { _1.attributes.slice(*SUGGESTION_COLUMNS) }
    record_kind_before
  end

  # After the Merge: what the kept side's fields became, and what else changed on it. Read afresh,
  # leaving the merge's own copy as it is, so its callbacks still see what changed on commit.
  def after!
    @kept = @kept.class.find(@kept.id)
    before = @data.delete("kept_attributes")
    @data["fields"] = before.filter_map do |column, value|
      [ column, value, @kept[column] ] unless value.to_s == @kept[column].to_s
    end
    record_kind_after
    self
  end

  # What the kind does as the two merge, after the rows have moved (HandMerge#perform).
  def merge_kind!(hand); end

  # Once the Merge is recorded, in its transaction: the Merges it leaves surely the same, recorded
  # as caused by it.
  def follow_on!(merge); end

  # The other side's rows go back first: a Contact is valid only with a name or an address.
  def split!
    unmerge_kind
    move_rows_back
    @other.update!(merged_into: nil)
    @kept.class.where(id: @data["pointers"]).update_all(merged_into_id: @other.id)
    restore_kept_fields
    restore_kind
    restore_suggestions
    @kept.reload
    @other.reload
  end

  # What the kept record's kind queues once a Merge has committed, and again once it is undone,
  # for the two now apart. Subclasses add their own to these.
  #
  # Contacts a Merge of two Companies or two Agencies moved may now be at one Company or Agency
  # with someone already known there, so the Contact rules run for them (LikelyDuplicates); once
  # it is undone, what those rules suggested only for that goes.
  def queue_after_merge = moved_contacts.find_each { LikelyDuplicates.suggest_contacts(_1) }
  def queue_after_undo = LikelyDuplicates.drop_apart(moved_contacts)

  # The email addresses the other side had when it was merged away. Only Contacts have any.
  def other_addresses = []

  # Once split, the pair is recorded as not the same (Merge.not_same?), so it is never merged
  # automatically again.
  def mark_not_same!
    suggestion = MergeSuggestion.of_pair(@kept, @other).first_or_initialize(record: @kept, other_record: @other)
    suggestion.reason ||= MergeSuggestion::REASONS.fetch(@data["reason"].to_sym, MergeSuggestion::REASONS[:merged_by_hand])
    suggestion.update!(state: :not_same)
  end

  # The ids of the other side's rows of association that the Merge moved to the kept one.
  def moved_ids(association) = @data["rows"].fetch(association.to_s, [])

  private

  # Only Companies and Agencies move Contacts.
  def moved_contacts = Contact.where(id: moved_ids(:contacts))

  def record_kind_before; end
  def record_kind_after; end
  def unmerge_kind; end
  def restore_kind; end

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

  # The other side's Merge suggestions with third records come back to it. Merges recorded before
  # every kind had Merge suggestions kept none.
  def restore_suggestions
    @data.fetch("suggestions", []).each do |attributes|
      ids = attributes.values_at("record_id", "other_record_id")
      next if ids.sort == [ @kept.id, @other.id ].sort

      records = @kept.class.where(id: ids).to_a
      next if records.size < 2 || MergeSuggestion.of_pair(*records).where.not(id: attributes["id"]).exists?

      MergeSuggestion.find_or_initialize_by(id: attributes["id"]).update!(attributes.except("id"))
    end
  end

  # A field the Merge took from the other side goes back, unless it has changed since.
  def restore_kept_fields
    @data["fields"].each do |column, before, after|
      @kept[column] = before if @kept[column].to_s == after.to_s
    end
    @kept.save! if @kept.changed?
  end
end
