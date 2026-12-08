# When automatic merges ship, the open Merge suggestions are checked once against their rules, and
# the pairs the tracker is sure of are merged, each with a Flag (docs/adr/0002-automatic-merges.md).
class MergeOpenSuggestionsAutomatically < ActiveRecord::Migration[8.1]
  def up
    AutomaticMerge.sweep_open_suggestions!
  end

  def down
  end
end
