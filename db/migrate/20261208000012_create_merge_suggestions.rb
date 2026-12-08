class CreateMergeSuggestions < ActiveRecord::Migration[8.1]
  def change
    # Two Opportunities that look like the same one, for the owner to merge or keep apart.
    create_table :merge_suggestions do |t|
      t.references :opportunity, null: false, foreign_key: true
      t.references :other_opportunity, null: false, foreign_key: { to_table: :opportunities }
      t.text :reason, null: false
      # The Email that made them look alike, when there was one.
      t.references :email, foreign_key: true
      # open, merged, not_same
      t.string :state, null: false, default: "open"
      t.timestamps
    end
    add_index :merge_suggestions, :state
  end
end
