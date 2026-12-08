# A change to a field that already has a value, or is locked, read from an Email and waiting for
# the owner. Shown under its field and on the Review list. The owner uses it or keeps their own.
class SuggestedChange < ApplicationRecord
  STATES = { open: "open", used: "used", kept: "kept" }.freeze

  belongs_to :record, polymorphic: true
  belongs_to :email

  enum :state, STATES, validate: true

  validates :field_name, presence: true
  validate :field_exists_on_record

  scope :for_field, ->(field) { where(field_name: field.to_s) }

  # Puts the Email's value in the field. A locked field stays locked: the owner chose this value.
  def use!
    transaction do
      record.update!(field_name => proposed_value)
      update!(state: :used)
    end
  end

  def keep!
    update!(state: :kept)
  end

  private

  def field_exists_on_record
    return if record.nil? || record.has_attribute?(field_name)

    errors.add(:field_name, "is not a field of #{record_type}")
  end
end
