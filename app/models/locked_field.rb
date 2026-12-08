# A field the owner edited by hand. Only the owner changes it until they unlock it; anything read
# from an Email about it becomes a Suggested change.
class LockedField < ApplicationRecord
  belongs_to :record, polymorphic: true

  validates :field_name, presence: true, uniqueness: { scope: [ :record_type, :record_id ] }
end
