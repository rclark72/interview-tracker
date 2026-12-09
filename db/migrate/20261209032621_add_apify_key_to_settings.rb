class AddApifyKeyToSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :settings, :apify_api_key, :text
    add_column :settings, :apify_key_failure, :string
  end
end
