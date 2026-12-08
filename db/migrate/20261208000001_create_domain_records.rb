class CreateDomainRecords < ActiveRecord::Migration[8.1]
  def change
    create_table :companies do |t|
      t.string :name, null: false
      t.text :notes
      t.timestamps
    end

    create_table :agencies do |t|
      t.string :name, null: false
      t.timestamps
    end

    # An email domain belongs to exactly one Company or Agency.
    create_table :organization_domains do |t|
      t.references :organization, polymorphic: true, null: false
      t.string :domain, null: false
      t.timestamps
    end
    add_index :organization_domains, :domain, unique: true

    create_table :opportunities do |t|
      t.string :stage, null: false
      t.references :company, foreign_key: true
      t.references :agency, foreign_key: true
      t.string :role_title
      t.string :role_level
      t.string :role_location
      t.string :role_remote
      t.string :role_employment_type
      t.string :role_compensation
      t.string :role_posting_url
      t.text :role_other_details
      t.text :offer_note
      t.text :prep_notes
      t.references :merged_into, foreign_key: { to_table: :opportunities }
      t.timestamps
    end
    add_index :opportunities, :stage

    create_table :emails do |t|
      t.string :message_id, null: false
      t.string :gm_msgid
      t.string :gm_thrid
      t.string :in_reply_to
      t.text :references_header
      t.string :from_address, null: false
      t.string :from_name
      t.json :to_addresses, null: false, default: []
      t.json :cc_addresses, null: false, default: []
      t.datetime :sent_at, null: false
      t.string :time_zone_offset
      t.string :subject
      t.string :direction, null: false
      t.string :processing_state, null: false, default: "unprocessed"
      t.boolean :relevant
      t.text :relevance_reason
      t.timestamps
    end
    add_index :emails, :message_id, unique: true
    add_index :emails, :gm_thrid

    create_table :opportunity_emails do |t|
      t.references :opportunity, null: false, foreign_key: true
      t.references :email, null: false, foreign_key: true
      t.timestamps
    end
    add_index :opportunity_emails, [ :opportunity_id, :email_id ], unique: true

    create_table :stage_changes do |t|
      t.references :opportunity, null: false, foreign_key: true
      t.string :from_stage
      t.string :to_stage, null: false
      t.datetime :changed_at, null: false
      t.string :cause, null: false
      t.references :email, foreign_key: true
      t.timestamps
    end

    create_table :contacts do |t|
      t.string :name
      t.references :employer, polymorphic: true
      t.timestamps
    end

    create_table :contact_addresses do |t|
      t.references :contact, null: false, foreign_key: true
      t.string :address, null: false
      t.timestamps
    end
    add_index :contact_addresses, :address, unique: true

    create_table :participants do |t|
      t.references :contact, null: false, foreign_key: true
      t.references :opportunity, null: false, foreign_key: true
      t.string :part, null: false
      t.timestamps
    end
    add_index :participants, [ :opportunity_id, :contact_id, :part ], unique: true

    create_table :interviews do |t|
      t.references :opportunity, null: false, foreign_key: true
      t.string :kind, null: false
      t.string :status, null: false
      t.datetime :starts_at
      t.string :time_zone
      t.integer :duration_minutes
      t.string :calendar_uid
      t.text :notes
      t.timestamps
    end
    add_index :interviews, :starts_at

    create_table :interview_contacts do |t|
      t.references :interview, null: false, foreign_key: true
      t.references :contact, null: false, foreign_key: true
      t.timestamps
    end
    add_index :interview_contacts, [ :interview_id, :contact_id ], unique: true
  end
end
