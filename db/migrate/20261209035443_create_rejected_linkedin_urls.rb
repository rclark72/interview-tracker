# Contact profiles spec, section 4: LinkedIn URLs the owner said are not a Contact, never offered
# for that Contact again.
class CreateRejectedLinkedinUrls < ActiveRecord::Migration[8.1]
  def change
    create_table :rejected_linkedin_urls do |t|
      t.references :contact, null: false, foreign_key: true
      t.string :linkedin_url, null: false
      t.timestamps
    end
    add_index :rejected_linkedin_urls, %i[contact_id linkedin_url], unique: true
  end
end
