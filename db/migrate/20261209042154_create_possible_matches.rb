# Contact profiles spec, section 4: the LinkedIn profiles a search found that might be a Contact's,
# kept on the Contact so reopening doesn't search again.
class CreatePossibleMatches < ActiveRecord::Migration[8.1]
  def change
    create_table :possible_matches do |t|
      t.references :contact, null: false, foreign_key: true
      t.string :linkedin_url, null: false
      t.string :slug, null: false
      t.string :name
      t.string :headline
      t.string :location
      t.string :photo_url
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :possible_matches, %i[contact_id linkedin_url], unique: true
  end
end
