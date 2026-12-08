class CreateExtractions < ActiveRecord::Migration[8.1]
  def change
    create_table :extractions do |t|
      t.references :email, null: false, foreign_key: true
      # main: one per incoming Email that passed the prefilter. sent_mail: the narrow call for the
      # owner's own message, about one Opportunity's open Deadlines.
      t.string :kind, null: false
      t.references :opportunity, foreign_key: true
      t.json :candidate_ids, default: [], null: false
      # thread: candidates came from the thread's links. shortlist: from domains and Contacts.
      t.string :candidate_source
      t.string :provider, null: false
      t.string :model, null: false
      t.integer :prompt_version, null: false
      t.integer :preparer_version
      t.text :input, null: false
      t.text :raw_answer
      t.json :answer
      t.text :error
      t.integer :input_tokens
      t.integer :output_tokens
      t.integer :duration_ms
      t.timestamps
    end
    add_index :extractions, [ :email_id, :kind, :model, :prompt_version ]
  end
end
