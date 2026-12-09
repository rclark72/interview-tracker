# Contact profiles spec, section 5: what LinkedIn says about a Contact whose profile the owner has
# confirmed. Columns only for what the tracker looks up or checks; the rest is read from the raw
# record, kept whole. The photo is a small copy, as LinkedIn's links expire.
class CreateContactProfiles < ActiveRecord::Migration[8.1]
  def change
    create_table :contact_profiles do |t|
      t.references :contact, null: false, foreign_key: true, index: { unique: true }
      t.string :linkedin_url, null: false, index: { unique: true }
      t.string :slug, null: false
      t.string :name
      t.string :headline
      t.string :location
      t.string :current_title
      t.string :current_company_name
      t.string :current_company_linkedin_url
      t.string :status, null: false, default: "looking_up"
      t.string :failure_reason
      t.datetime :looked_up_at
      t.json :raw
      t.binary :photo
      t.string :photo_content_type
      t.timestamps
    end
  end
end
