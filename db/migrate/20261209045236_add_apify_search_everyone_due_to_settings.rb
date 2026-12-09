# Set when an Apify key is saved where there was none, until a test of it passes and everyone who
# would have been searched on their own is searched (docs/contact-profiles-spec.md section 9).
class AddApifySearchEveryoneDueToSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :settings, :apify_search_everyone_due, :boolean, default: false, null: false
  end
end
