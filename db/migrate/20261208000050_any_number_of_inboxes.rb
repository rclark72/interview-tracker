# Any number of Inboxes, each Paused or not, each with its own Backfill and its own prompt to skim
# the senders of its Filtered emails. Existing Inboxes and their mail are kept as they are: the
# once-only prompt the owner may already have seen carries over to every Inbox that exists now.
class AnyNumberOfInboxes < ActiveRecord::Migration[8.1]
  def up
    add_column :inboxes, :paused_at, :datetime
    # Emails stored from this time until backfilled_at came in with a Backfill. Blank means from
    # the start, as for a newly added Inbox.
    add_column :inboxes, :backfill_from, :datetime
    add_column :inboxes, :filtered_senders_prompted_at, :datetime

    execute <<~SQL
      UPDATE inboxes
      SET filtered_senders_prompted_at = (SELECT filtered_senders_prompted_at FROM settings ORDER BY id LIMIT 1)
    SQL
    remove_column :settings, :filtered_senders_prompted_at
  end

  def down
    add_column :settings, :filtered_senders_prompted_at, :datetime
    execute <<~SQL
      UPDATE settings SET filtered_senders_prompted_at = (SELECT MIN(filtered_senders_prompted_at) FROM inboxes)
    SQL
    remove_column :inboxes, :filtered_senders_prompted_at
    remove_column :inboxes, :backfill_from
    remove_column :inboxes, :paused_at
  end
end
