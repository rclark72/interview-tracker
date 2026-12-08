class CreateLockedFields < ActiveRecord::Migration[8.1]
  def change
    create_table :locked_fields do |t|
      t.references :record, polymorphic: true, null: false
      t.string :field_name, null: false
      t.timestamps
    end
    add_index :locked_fields, [ :record_type, :record_id, :field_name ], unique: true
  end
end
