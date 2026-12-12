# When every Merge became automatic when sure and undoable, the Companies, Agencies and Contacts
# already in the tracker, and the open Merge suggestions, are checked once against the new rules,
# and the sure ones are merged, each with a Flag (docs/adr/0004-every-merge-automatic-and-undoable.md).
# This only marks that pass due on a tracker in use; MergeSureDuplicatesJob runs it once the app
# starts. bin/setup migrates before Redis is up, and each Merge queues jobs (Company profile
# lookups, LinkedIn searches, Interviewer briefs), so the pass can't run here. A new tracker has
# nothing to check, so nothing is due.
class AddSureDuplicatesDueToSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :settings, :sure_duplicates_due, :boolean, default: false, null: false
    up_only { execute "UPDATE settings SET sure_duplicates_due = #{connection.quoted_true}" }
  end
end
