# A change to a field that already has a value, or is locked, waiting for the owner. It comes from
# an Email, or from a Merge where both sides held a different value: the value the one that carried
# on did not keep (docs/adr/0004-every-merge-automatic-and-undoable.md). Shown under its field and
# on the Review list, with where it came from. The owner uses it or keeps their own. Undoing the
# Merge it came from removes it.
#
# A field may be a record the owner picks, such as an Opportunity's Company: its value is kept as
# that record's GlobalID.
class SuggestedChange < ApplicationRecord
  STATES = { open: "open", used: "used", kept: "kept" }.freeze

  belongs_to :record, polymorphic: true
  belongs_to :email, optional: true
  belongs_to :merge, optional: true

  enum :state, STATES, validate: true

  validates :field_name, presence: true
  validate :field_exists_on_record
  validate :from_an_email_or_a_merge

  scope :for_field, ->(field) { where(field_name: field.to_s) }

  # value as proposed_value keeps it: a record by its GlobalID, anything else as text.
  def self.stored(value) = value.is_a?(ActiveRecord::Base) ? value.to_global_id.to_s : value.to_s

  # The value proposed, a record for a field that points at one.
  def proposed
    return proposed_value unless record_field?

    GlobalID::Locator.locate(proposed_value)
  end

  # Puts the proposed value in the field. A locked field stays locked: the owner chose this value.
  def use!
    transaction do
      record.update!(field_name => proposed)
      update!(state: :used)
    end
  end

  def keep!
    update!(state: :kept)
  end

  private

  def record_field? = record.class.reflect_on_association(field_name)&.belongs_to?

  def field_exists_on_record
    return if record.nil? || record.has_attribute?(field_name) || record_field?

    errors.add(:field_name, "is not a field of #{record_type}")
  end

  def from_an_email_or_a_merge
    errors.add(:base, "comes from an Email or a Merge") unless email.present? ^ merge.present?
  end
end
