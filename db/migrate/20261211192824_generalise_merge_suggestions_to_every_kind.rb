# A Merge suggestion names two Opportunities, two Companies, two Agencies or two Contacts
# (docs/adr/0004-every-merge-automatic-and-undoable.md), so its pair becomes two records of one
# kind. The Merges recorded so far kept the Opportunities' suggestions they moved under the old
# column names; their journals are rewritten so Undo reads the new ones.
class GeneraliseMergeSuggestionsToEveryKind < ActiveRecord::Migration[8.1]
  RENAMES = { "opportunity_id" => "record_id", "other_opportunity_id" => "other_record_id" }.freeze

  def up
    remove_foreign_key :merge_suggestions, column: :opportunity_id
    remove_foreign_key :merge_suggestions, column: :other_opportunity_id
    remove_index :merge_suggestions, [ :opportunity_id, :other_opportunity_id ]
    rename_column :merge_suggestions, :opportunity_id, :record_id
    rename_column :merge_suggestions, :other_opportunity_id, :other_record_id
    add_column :merge_suggestions, :record_type, :string, null: false, default: "Opportunity"
    add_column :merge_suggestions, :other_record_type, :string, null: false, default: "Opportunity"
    change_column_default :merge_suggestions, :record_type, from: "Opportunity", to: nil
    change_column_default :merge_suggestions, :other_record_type, from: "Opportunity", to: nil
    add_index :merge_suggestions, [ :record_type, :record_id, :other_record_id ], unique: true, name: "index_merge_suggestions_on_pair"
    add_index :merge_suggestions, [ :other_record_type, :other_record_id ]
    remove_index :merge_suggestions, :record_id
    remove_index :merge_suggestions, :other_record_id
    rewrite_journals(RENAMES)
  end

  def down
    rewrite_journals(RENAMES.invert)
    execute "DELETE FROM merge_suggestions WHERE record_type != 'Opportunity'"
    remove_index :merge_suggestions, name: "index_merge_suggestions_on_pair"
    remove_index :merge_suggestions, [ :other_record_type, :other_record_id ]
    remove_column :merge_suggestions, :record_type
    remove_column :merge_suggestions, :other_record_type
    rename_column :merge_suggestions, :record_id, :opportunity_id
    rename_column :merge_suggestions, :other_record_id, :other_opportunity_id
    add_index :merge_suggestions, :opportunity_id
    add_index :merge_suggestions, :other_opportunity_id
    add_index :merge_suggestions, [ :opportunity_id, :other_opportunity_id ], unique: true
    add_foreign_key :merge_suggestions, :opportunities, column: :opportunity_id
    add_foreign_key :merge_suggestions, :opportunities, column: :other_opportunity_id
  end

  private

  def rewrite_journals(renames)
    select_rows("SELECT id, journal FROM merges WHERE kept_type = 'Opportunity'").each do |id, journal|
      data = JSON.parse(journal)
      next unless data["suggestions"]

      data["suggestions"] = data["suggestions"].map { |suggestion| suggestion.transform_keys { renames.fetch(_1, _1) } }
      execute "UPDATE merges SET journal = #{connection.quote(data.to_json)} WHERE id = #{id.to_i}"
    end
  end
end
