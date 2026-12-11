# An Opportunity, Company, Agency or Contact, which can have Suggested changes waiting on its
# fields: from an Email about an Opportunity, or from a Merge that left a conflict
# (docs/adr/0004-every-merge-automatic-and-undoable.md).
module HasSuggestedChanges
  extend ActiveSupport::Concern

  included do
    has_many :suggested_changes, as: :record, dependent: :destroy
  end

  # The open Suggested changes shown under a field, oldest first: the newest from an Email, when
  # Emails disagree more than once, and the newest from a Merge. Every one is on the Review list.
  def open_suggested_changes_for(field)
    suggested_changes.select { _1.open? && _1.field_name == field.to_s }
                     .group_by { _1.merge_id.nil? }.values.map { _1.max_by(&:id) }.sort_by(&:id)
  end
end
