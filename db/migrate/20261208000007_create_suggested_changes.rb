class CreateSuggestedChanges < ActiveRecord::Migration[8.1]
  def change
    create_table :suggested_changes do |t|
      t.references :record, polymorphic: true, null: false
      t.string :field_name, null: false
      t.text :proposed_value
      t.references :email, null: false, foreign_key: true
      t.string :state, null: false, default: "open"
      t.timestamps
    end
    add_index :suggested_changes, [ :record_type, :record_id, :state ]
  end
end
