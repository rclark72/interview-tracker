class CreateFollowUps < ActiveRecord::Migration[8.1]
  def change
    # A step the owner owes on an Opportunity (release one spec, section 10).
    create_table :follow_ups do |t|
      t.references :opportunity, null: false, foreign_key: true
      # reply_owed, deadline, prep, thank_you, own
      t.string :kind, null: false
      t.text :what, null: false
      t.date :due_on
      # email, interview, by_hand
      t.string :source, null: false
      # The Email it was read from, or the Interview it was made for.
      t.references :email, foreign_key: true
      t.references :interview, foreign_key: true
      # open, done, not_needed
      t.string :state, null: false, default: "open"
      t.datetime :closed_at
      # Why it closed: by_hand, or the rule that closed it by itself.
      t.string :closed_reason
      t.references :closed_by_email, foreign_key: { to_table: :emails }
      # When the owner last reopened it: what was seen before then doesn't close it again.
      t.datetime :reopened_at
      t.timestamps
    end
    add_index :follow_ups, [ :opportunity_id, :state ]
  end
end
