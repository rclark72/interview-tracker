class CreateMergeSuggestions < ActiveRecord::Migration[8.1]
  def change
    # A proposal that two Opportunities are the same, for the owner to merge or dismiss. The pair
    # is stored lower id first, so each pair is suggested once.
    create_table :merge_suggestions do |t|
      t.references :opportunity, null: false, foreign_key: true
      t.references :other_opportunity, null: false, foreign_key: { to_table: :opportunities }
      # similar_role: same Company, similar Role titles. revealed_company: an Email revealed a
      # Company that already had an open Opportunity.
      t.string :reason, null: false
      t.references :email, foreign_key: true
      t.string :state, null: false, default: "open"
      t.timestamps
    end
    add_index :merge_suggestions, [ :opportunity_id, :other_opportunity_id ], unique: true
    add_index :merge_suggestions, :state

    # The SEQUENCE of the invite last read for this Interview, so an older invite never undoes a
    # newer one.
    add_column :interviews, :calendar_sequence, :integer
  end
end
