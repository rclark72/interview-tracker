# The Company merge that caused an Opportunity merge (AutomaticCompanyMerge), so undoing the
# Company merge undoes it first.
class AddCausedByToMerges < ActiveRecord::Migration[8.1]
  def change
    add_reference :merges, :caused_by, foreign_key: { to_table: :merges }
  end
end
