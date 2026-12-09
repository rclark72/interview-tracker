# Contact profiles spec, section 4: each Contact's search for Possible matches, and where it stands.
# What it searched with is kept, so a name-only search carries the strangers warning and an answer
# to an older search is never taken for the current one.
class CreateLinkedinSearches < ActiveRecord::Migration[8.1]
  def change
    create_table :linkedin_searches do |t|
      t.references :contact, null: false, foreign_key: true, index: { unique: true }
      t.string :status, null: false, default: "searching"
      t.string :failure_reason
      t.string :first_name, null: false
      t.string :last_name
      t.string :company_linkedin_url
      t.timestamps
    end
  end
end
