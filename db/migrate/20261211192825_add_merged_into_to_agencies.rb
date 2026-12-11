# A merged-away Agency stays, pointing at the one it went into, so Undo can bring it back
# (docs/adr/0004-every-merge-automatic-and-undoable.md), as a Company does.
class AddMergedIntoToAgencies < ActiveRecord::Migration[8.1]
  def change
    add_reference :agencies, :merged_into, foreign_key: { to_table: :agencies }
  end
end
