class CreateAutomaticMerges < ActiveRecord::Migration[8.1]
  def change
    # An Opportunity the tracker merged into another on its own (docs/adr/0002-automatic-merges.md),
    # with what the merge moved, so undoing its Flag can split the two apart again.
    create_table :automatic_merges do |t|
      t.references :kept_opportunity, null: false, foreign_key: { to_table: :opportunities }
      t.references :other_opportunity, null: false, foreign_key: { to_table: :opportunities }
      t.references :email, foreign_key: true
      t.json :journal, null: false, default: {}
      t.string :state, null: false, default: "merged"
      t.timestamps
    end
  end
end
