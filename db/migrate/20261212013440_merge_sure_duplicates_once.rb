# When every Merge became automatic when sure and undoable, the Companies, Agencies and Contacts
# already in the tracker, and the open Merge suggestions, are checked once against the new rules,
# and the sure ones are merged, each with a Flag (docs/adr/0004-every-merge-automatic-and-undoable.md).
# Hand merges made before every Merge was recorded have no record to undo, so they stay as they are.
class MergeSureDuplicatesOnce < ActiveRecord::Migration[8.1]
  def up
    ExistingDuplicates.merge_sure_ones!
  end

  def down
  end
end
