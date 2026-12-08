# Fields the owner can edit by hand. A hand edit locks the field; the owner can unlock it.
# The including model lists its editable fields in HAND_EDITABLE_FIELDS.
module LockableFields
  extend ActiveSupport::Concern

  class FieldNotEditable < StandardError; end

  included do
    has_many :locked_fields, as: :record, dependent: :destroy
    has_many :suggested_changes, as: :record, dependent: :destroy
  end

  def locked_field?(field)
    locked_field_names.include?(field.to_s)
  end

  def locked_field_names
    locked_fields.map(&:field_name)
  end

  # The open Suggested change for a field, newest first when Emails disagree more than once.
  def open_suggested_change_for(field)
    suggested_changes.select { _1.open? && _1.field_name == field.to_s }.max_by(&:id)
  end

  # Saves the owner's value and locks the field.
  def edit_by_hand!(field, value)
    field = editable_field!(field)
    transaction do
      update!(field => value.presence)
      locked_fields.find_or_create_by!(field_name: field) unless locked_field?(field)
      locked_fields.reset
    end
  end

  def unlock_field!(field)
    field = editable_field!(field)
    locked_fields.where(field_name: field).destroy_all
    locked_fields.reset
  end

  private

  def editable_field!(field)
    field = field.to_s
    raise FieldNotEditable, "#{field} cannot be edited by hand" unless self.class::HAND_EDITABLE_FIELDS.include?(field)

    field
  end
end
