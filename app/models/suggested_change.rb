# A change to a field that already has a value, or is locked, waiting for the owner. It comes from
# an Email, or from a Merge where both sides held a different value: the value the one that carried
# on did not keep (docs/adr/0004-every-merge-automatic-and-undoable.md). Shown under its field and
# on the Review list, with where it came from. The owner uses it or keeps their own. Undoing the
# Merge it came from removes it, and puts back the value it replaced if the owner used it.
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

  # Where it came from: its Email or its Merge.
  def source = merge || email

  # The Opportunity it changes, if it is on one rather than on a Company, an Agency or
  # a Contact.
  def opportunity = (record if record.is_a?(Opportunity))

  # The value proposed, a record for a field that points at one.
  def proposed = read(proposed_value)

  # Puts the proposed value in the field, keeping the value it replaces. A locked field stays
  # locked: the owner chose this value.
  def use!
    transaction do
      replaced = record.public_send(field_name)
      record.update!(field_name => proposed)
      update!(state: :used, replaced_value: SuggestedChange.stored(replaced))
    end
  end

  def keep!
    update!(state: :kept)
  end

  # Once its Merge is undone: puts back the value a use replaced, unless the field has changed since.
  def take_back!
    return unless used? && SuggestedChange.stored(record.public_send(field_name)) == proposed_value

    record.update!(field_name => read(replaced_value).presence)
  end

  private

  def read(value)
    return value unless record_field?

    value.present? ? GlobalID::Locator.locate(value) : nil
  end

  def record_field? = record.class.reflect_on_association(field_name)&.belongs_to?

  def field_exists_on_record
    return if record.nil? || record.has_attribute?(field_name) || record_field?

    errors.add(:field_name, "is not a field of #{record_type}")
  end

  def from_an_email_or_a_merge
    errors.add(:base, "comes from an Email or a Merge") unless email.present? ^ merge.present?
  end
end
