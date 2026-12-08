class CreateCompanyProfiles < ActiveRecord::Migration[8.1]
  def change
    # What the web says about a Company (docs/adr/0001-company-profiles-from-the-web.md).
    create_table :company_profiles do |t|
      t.references :company, null: false, foreign_key: true, index: { unique: true }
      t.string :status, null: false, default: "looking_up"
      t.string :looked_up_by
      # The website the owner gave after saying the last profile was the wrong company.
      t.string :given_website
      t.string :website
      t.string :linkedin_url
      t.string :summary
      t.text :description
      t.string :industry
      t.string :headcount
      t.string :headquarters
      t.integer :founded_year
      t.string :ownership
      t.string :total_funding
      t.string :last_round
      t.string :last_round_on
      t.json :sources, null: false, default: []
      t.string :brand_colour
      t.string :failure_reason
      t.datetime :looked_up_at
      t.timestamps
    end

    # Brandfetch's Logo API client ID. It is public by design (it goes in each logo's URL), so
    # it is not encrypted like the API keys.
    add_column :settings, :brandfetch_client_id, :string
  end
end
