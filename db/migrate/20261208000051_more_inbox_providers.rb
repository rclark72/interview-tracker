# More providers, and Other IMAP server. A known provider's server comes from Inbox::PROVIDERS;
# Other IMAP server keeps its own here. special_mailboxes holds the Sent and Archive folders the
# server named. first_backfilled_at keeps when an Inbox's very first Backfill finished, since
# backfilled_at moves with each later one (a resume, or a folder read for the first time).
class MoreInboxProviders < ActiveRecord::Migration[8.1]
  def change
    change_table :inboxes, bulk: true do |t|
      t.string :host
      t.integer :port
      t.string :security
      t.string :login
      t.string :sent_mailbox
      t.json :special_mailboxes, null: false, default: {}
      t.datetime :first_backfilled_at
    end

    reversible do |direction|
      direction.up { execute "UPDATE inboxes SET first_backfilled_at = backfilled_at" }
    end
  end
end
