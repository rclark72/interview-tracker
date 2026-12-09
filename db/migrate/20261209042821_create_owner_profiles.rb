# Contact profiles spec, section 3: what LinkedIn says about the owner, from "Your LinkedIn URL" in
# Settings. At most one row: singleton is always true, and unique. Stored like a Contact profile
# (section 5): the same columns, the raw record kept whole and a small copy of the photo.
class CreateOwnerProfiles < ActiveRecord::Migration[8.1]
  def change
    create_table :owner_profiles do |t|
      t.string :linkedin_url, null: false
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
      t.boolean :singleton, null: false, default: true
      t.timestamps
      t.index :singleton, unique: true
    end
  end
end
