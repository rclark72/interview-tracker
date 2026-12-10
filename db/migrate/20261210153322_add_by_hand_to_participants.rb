# The owner setting a Contact's parts on an Opportunity by hand locks them: email adds no other
# part for that Contact there until the owner unlocks them.
class AddByHandToParticipants < ActiveRecord::Migration[8.1]
  def change
    add_column :participants, :by_hand, :boolean, null: false, default: false
  end
end
