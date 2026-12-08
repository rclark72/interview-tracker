class CreateInboxes < ActiveRecord::Migration[8.1]
  def change
    create_table :inboxes do |t|
      t.string :provider, null: false
      t.string :address, null: false
      t.text :app_password
      t.string :status, null: false, default: "not_set_up"
      t.text :last_error
      t.timestamps
    end
    add_index :inboxes, :address, unique: true

    # Where a sync left off in one mailbox: UIDs only mean something within one UIDVALIDITY.
    create_table :mailbox_cursors do |t|
      t.references :inbox, null: false, foreign_key: true
      t.string :mailbox, null: false
      t.bigint :uidvalidity, null: false
      t.bigint :last_uid, null: false, default: 0
      t.timestamps
    end
    add_index :mailbox_cursors, [ :inbox_id, :mailbox ], unique: true

    change_table :emails do |t|
      t.references :inbox, null: false, foreign_key: true
      # Where the message sits on the server, so its body can be fetched on request.
      t.string :mailbox, null: false
      t.bigint :uidvalidity, null: false
      t.bigint :uid, null: false
      t.string :thread_key, null: false
      t.boolean :bulk, null: false, default: false
      t.text :raw_source
    end
    add_index :emails, [ :inbox_id, :gm_msgid ], unique: true, where: "gm_msgid IS NOT NULL"
    add_index :emails, [ :inbox_id, :thread_key ]
  end
end
