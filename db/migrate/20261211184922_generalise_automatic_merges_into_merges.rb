# Every Merge is recorded, by hand or automatic, for Opportunities, Companies and Contacts
# (docs/adr/0004-every-merge-automatic-and-undoable.md). The Automatic merges recorded so far
# carry over, with their Flags.
class GeneraliseAutomaticMergesIntoMerges < ActiveRecord::Migration[8.1]
  def up
    create_table :merges do |t|
      t.references :kept, polymorphic: true, null: false
      t.references :other, polymorphic: true, null: false
      t.boolean :automatic, null: false, default: false
      t.references :email, foreign_key: true
      t.json :journal, null: false, default: {}
      t.string :state, null: false, default: "merged"
      t.timestamps
    end

    execute <<~SQL
      INSERT INTO merges (id, kept_type, kept_id, other_type, other_id, automatic, email_id, journal, state, created_at, updated_at)
      SELECT id, 'Opportunity', kept_opportunity_id, 'Opportunity', other_opportunity_id, 1, email_id, journal, state, created_at, updated_at
      FROM automatic_merges
    SQL
    execute "UPDATE flags SET record_type = 'Merge' WHERE record_type = 'AutomaticMerge'"
    drop_table :automatic_merges
  end

  def down
    create_table :automatic_merges do |t|
      t.references :kept_opportunity, null: false, foreign_key: { to_table: :opportunities }
      t.references :other_opportunity, null: false, foreign_key: { to_table: :opportunities }
      t.references :email, foreign_key: true
      t.json :journal, null: false, default: {}
      t.string :state, null: false, default: "merged"
      t.timestamps
    end

    execute <<~SQL
      INSERT INTO automatic_merges (id, kept_opportunity_id, other_opportunity_id, email_id, journal, state, created_at, updated_at)
      SELECT id, kept_id, other_id, email_id, journal, state, created_at, updated_at
      FROM merges WHERE automatic = 1 AND kept_type = 'Opportunity'
    SQL
    execute "DELETE FROM flags WHERE record_type = 'Merge' AND record_id NOT IN (SELECT id FROM automatic_merges)"
    execute "UPDATE flags SET record_type = 'AutomaticMerge' WHERE record_type = 'Merge'"
    drop_table :merges
  end
end
