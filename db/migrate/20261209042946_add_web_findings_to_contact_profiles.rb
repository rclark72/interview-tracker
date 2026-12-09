class AddWebFindingsToContactProfiles < ActiveRecord::Migration[8.1]
  def change
    add_column :contact_profiles, :web_findings, :json
    add_column :contact_profiles, :web_findings_status, :string
  end
end
