# A merged-away Company or Contact stays, pointing at the one it went into, so Undo can bring it
# back (docs/adr/0004-every-merge-automatic-and-undoable.md).
class AddMergedIntoToCompaniesAndContacts < ActiveRecord::Migration[8.1]
  def change
    add_reference :companies, :merged_into, foreign_key: { to_table: :companies }
    add_reference :contacts, :merged_into, foreign_key: { to_table: :contacts }
  end
end
