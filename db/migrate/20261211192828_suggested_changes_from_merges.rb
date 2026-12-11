# A Suggested change can come from a Merge as well as from an Email: a field where both sides held
# a different value (docs/adr/0004-every-merge-automatic-and-undoable.md).
class SuggestedChangesFromMerges < ActiveRecord::Migration[8.1]
  def change
    change_column_null :suggested_changes, :email_id, true
    add_reference :suggested_changes, :merge, foreign_key: true
  end
end
