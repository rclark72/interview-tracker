class AddMergeSuggestionPairsAndCalendarSequence < ActiveRecord::Migration[8.1]
  def change
    # Each pair of Opportunities is suggested once, stored lower id first.
    add_index :merge_suggestions, [ :opportunity_id, :other_opportunity_id ], unique: true

    # The SEQUENCE of the invite last read for this Interview, so an older invite never undoes a
    # newer one.
    add_column :interviews, :calendar_sequence, :integer
  end
end
