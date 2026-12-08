class CreateFlags < ActiveRecord::Migration[8.1]
  def change
    # A change already made from an Email that the owner should confirm or undo.
    create_table :flags do |t|
      # The record that changed: an Opportunity, Company or Agency.
      t.references :record, polymorphic: true, null: false
      # created: the Email started the record. field: one field was filled. stage: the Stage moved.
      t.string :change_kind, null: false
      t.string :field_name
      t.text :before_value
      t.text :after_value
      # low_confidence, new_company, new_agency, several_candidates, closing_stage
      t.string :reason, null: false
      t.references :email, null: false, foreign_key: true
      t.string :state, null: false, default: "open"
      t.timestamps
    end
    add_index :flags, :state
  end
end
