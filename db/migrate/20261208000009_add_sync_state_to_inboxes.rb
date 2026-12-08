class AddSyncStateToInboxes < ActiveRecord::Migration[8.1]
  def change
    # When this Inbox's first 2-month backfill finished; blank until it has. Later slices key
    # off it (the one-time Filtered emails prompt, backfill-only rules).
    add_column :inboxes, :backfilled_at, :datetime
    # Set while a poll reads this Inbox, so a Sync now during a scheduled poll doesn't read it twice.
    add_column :inboxes, :syncing_since, :datetime
  end
end
