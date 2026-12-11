class AddReplacedValueToSuggestedChanges < ActiveRecord::Migration[8.1]
  def change
    add_column :suggested_changes, :replaced_value, :text
  end
end
