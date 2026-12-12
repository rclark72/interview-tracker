# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_12_015024) do
  create_table "agencies", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name_key", null: false
    t.integer "merged_into_id"
    t.index ["merged_into_id"], name: "index_agencies_on_merged_into_id"
    t.index ["name_key"], name: "index_agencies_on_name_key"
  end

  create_table "companies", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "merged_into_id"
    t.string "name_key", null: false
    t.index ["merged_into_id"], name: "index_companies_on_merged_into_id"
    t.index ["name_key"], name: "index_companies_on_name_key"
  end

  create_table "company_profiles", force: :cascade do |t|
    t.integer "company_id", null: false
    t.string "status", default: "looking_up", null: false
    t.string "looked_up_by"
    t.string "given_website"
    t.string "website"
    t.string "linkedin_url"
    t.string "summary"
    t.text "description"
    t.string "industry"
    t.string "headcount"
    t.string "headquarters"
    t.integer "founded_year"
    t.string "ownership"
    t.string "total_funding"
    t.string "last_round"
    t.string "last_round_on"
    t.json "sources", default: [], null: false
    t.string "brand_colour"
    t.string "failure_reason"
    t.datetime "looked_up_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "key_failure"
    t.index ["company_id"], name: "index_company_profiles_on_company_id", unique: true
  end

  create_table "contact_addresses", force: :cascade do |t|
    t.integer "contact_id", null: false
    t.string "address", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["address"], name: "index_contact_addresses_on_address", unique: true
    t.index ["contact_id"], name: "index_contact_addresses_on_contact_id"
  end

  create_table "contact_profiles", force: :cascade do |t|
    t.integer "contact_id", null: false
    t.string "linkedin_url", null: false
    t.string "slug", null: false
    t.string "name"
    t.string "headline"
    t.string "location"
    t.string "current_title"
    t.string "current_company_name"
    t.string "current_company_linkedin_url"
    t.string "status", default: "looking_up", null: false
    t.string "failure_reason"
    t.datetime "looked_up_at"
    t.json "raw"
    t.binary "photo"
    t.string "photo_content_type"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "web_findings"
    t.string "web_findings_status"
    t.index ["contact_id"], name: "index_contact_profiles_on_contact_id", unique: true
    t.index ["linkedin_url"], name: "index_contact_profiles_on_linkedin_url", unique: true
  end

  create_table "contacts", force: :cascade do |t|
    t.string "name"
    t.string "employer_type"
    t.integer "employer_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "merged_into_id"
    t.index ["employer_type", "employer_id"], name: "index_contacts_on_employer"
    t.index ["merged_into_id"], name: "index_contacts_on_merged_into_id"
  end

  create_table "emails", force: :cascade do |t|
    t.string "message_id", null: false
    t.string "gm_msgid"
    t.string "gm_thrid"
    t.string "in_reply_to"
    t.text "references_header"
    t.string "from_address", null: false
    t.string "from_name"
    t.json "to_addresses", default: [], null: false
    t.json "cc_addresses", default: [], null: false
    t.datetime "sent_at", null: false
    t.string "time_zone_offset"
    t.string "subject"
    t.string "direction", null: false
    t.string "processing_state", default: "unprocessed", null: false
    t.boolean "relevant"
    t.text "relevance_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "inbox_id", null: false
    t.string "mailbox", null: false
    t.bigint "uidvalidity", null: false
    t.bigint "uid", null: false
    t.string "thread_key", null: false
    t.boolean "bulk", default: false, null: false
    t.text "raw_source"
    t.text "prepared_text"
    t.integer "preparer_version"
    t.boolean "prepared_text_cut", default: false, null: false
    t.string "prefilter_rule"
    t.index ["gm_thrid"], name: "index_emails_on_gm_thrid"
    t.index ["inbox_id", "gm_msgid"], name: "index_emails_on_inbox_id_and_gm_msgid", unique: true, where: "gm_msgid IS NOT NULL"
    t.index ["inbox_id", "thread_key"], name: "index_emails_on_inbox_id_and_thread_key"
    t.index ["inbox_id"], name: "index_emails_on_inbox_id"
    t.index ["message_id"], name: "index_emails_on_message_id", unique: true
  end

  create_table "extractions", force: :cascade do |t|
    t.integer "email_id", null: false
    t.string "kind", null: false
    t.integer "opportunity_id"
    t.json "candidate_ids", default: [], null: false
    t.string "candidate_source"
    t.string "provider", null: false
    t.string "model", null: false
    t.integer "prompt_version", null: false
    t.integer "preparer_version"
    t.text "input", null: false
    t.text "raw_answer"
    t.json "answer"
    t.text "error"
    t.integer "input_tokens"
    t.integer "output_tokens"
    t.integer "duration_ms"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "key_failure"
    t.index ["email_id", "kind", "model", "prompt_version"], name: "idx_on_email_id_kind_model_prompt_version_8b74e3b26b"
    t.index ["email_id"], name: "index_extractions_on_email_id"
    t.index ["opportunity_id"], name: "index_extractions_on_opportunity_id"
  end

  create_table "flags", force: :cascade do |t|
    t.string "record_type", null: false
    t.integer "record_id", null: false
    t.string "change_kind", null: false
    t.string "field_name"
    t.text "before_value"
    t.text "after_value"
    t.string "reason", null: false
    t.integer "email_id"
    t.string "state", default: "open", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_id"], name: "index_flags_on_email_id"
    t.index ["record_type", "record_id"], name: "index_flags_on_record"
    t.index ["state"], name: "index_flags_on_state"
  end

  create_table "follow_ups", force: :cascade do |t|
    t.integer "opportunity_id", null: false
    t.string "kind", null: false
    t.text "what", null: false
    t.date "due_on"
    t.string "source", null: false
    t.integer "email_id"
    t.integer "interview_id"
    t.string "state", default: "open", null: false
    t.datetime "closed_at"
    t.string "closed_reason"
    t.integer "closed_by_email_id"
    t.datetime "reopened_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["closed_by_email_id"], name: "index_follow_ups_on_closed_by_email_id"
    t.index ["email_id"], name: "index_follow_ups_on_email_id"
    t.index ["interview_id"], name: "index_follow_ups_on_interview_id"
    t.index ["opportunity_id", "state"], name: "index_follow_ups_on_opportunity_id_and_state"
    t.index ["opportunity_id"], name: "index_follow_ups_on_opportunity_id"
  end

  create_table "inboxes", force: :cascade do |t|
    t.string "provider", null: false
    t.string "address", null: false
    t.text "app_password"
    t.string "status", default: "not_set_up", null: false
    t.text "last_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "backfilled_at"
    t.datetime "syncing_since"
    t.datetime "paused_at"
    t.datetime "backfill_from"
    t.datetime "filtered_senders_prompted_at"
    t.string "host"
    t.integer "port"
    t.string "security"
    t.string "login"
    t.string "sent_mailbox"
    t.json "special_mailboxes", default: {}, null: false
    t.datetime "first_backfilled_at"
    t.index ["address"], name: "index_inboxes_on_address", unique: true
  end

  create_table "interview_contacts", force: :cascade do |t|
    t.integer "interview_id", null: false
    t.integer "contact_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id"], name: "index_interview_contacts_on_contact_id"
    t.index ["interview_id", "contact_id"], name: "index_interview_contacts_on_interview_id_and_contact_id", unique: true
    t.index ["interview_id"], name: "index_interview_contacts_on_interview_id"
  end

  create_table "interviewer_briefs", force: :cascade do |t|
    t.integer "interview_id", null: false
    t.integer "contact_profile_id", null: false
    t.string "status"
    t.json "content"
    t.string "model"
    t.datetime "written_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_profile_id"], name: "index_interviewer_briefs_on_contact_profile_id"
    t.index ["interview_id", "contact_profile_id"], name: "index_interviewer_briefs_on_interview_and_contact_profile", unique: true
  end

  create_table "interviews", force: :cascade do |t|
    t.integer "opportunity_id", null: false
    t.string "kind", null: false
    t.string "status", null: false
    t.datetime "starts_at"
    t.string "time_zone"
    t.integer "duration_minutes"
    t.string "calendar_uid"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "calendar_sequence"
    t.json "earlier_starts_at", default: [], null: false
    t.datetime "time_read_at"
    t.index ["opportunity_id"], name: "index_interviews_on_opportunity_id"
    t.index ["starts_at"], name: "index_interviews_on_starts_at"
  end

  create_table "linkedin_searches", force: :cascade do |t|
    t.integer "contact_id", null: false
    t.string "status", default: "searching", null: false
    t.string "failure_reason"
    t.string "first_name", null: false
    t.string "last_name"
    t.string "company_linkedin_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id"], name: "index_linkedin_searches_on_contact_id", unique: true
  end

  create_table "locked_fields", force: :cascade do |t|
    t.string "record_type", null: false
    t.integer "record_id", null: false
    t.string "field_name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "field_name"], name: "idx_on_record_type_record_id_field_name_0df2b5fa0d", unique: true
    t.index ["record_type", "record_id"], name: "index_locked_fields_on_record"
  end

  create_table "mailbox_cursors", force: :cascade do |t|
    t.integer "inbox_id", null: false
    t.string "mailbox", null: false
    t.bigint "uidvalidity", null: false
    t.bigint "last_uid", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["inbox_id", "mailbox"], name: "index_mailbox_cursors_on_inbox_id_and_mailbox", unique: true
    t.index ["inbox_id"], name: "index_mailbox_cursors_on_inbox_id"
  end

  create_table "merge_suggestions", force: :cascade do |t|
    t.integer "record_id", null: false
    t.integer "other_record_id", null: false
    t.text "reason", null: false
    t.integer "email_id"
    t.string "state", default: "open", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "record_type", null: false
    t.string "other_record_type", null: false
    t.index ["email_id"], name: "index_merge_suggestions_on_email_id"
    t.index ["other_record_type", "other_record_id"], name: "idx_on_other_record_type_other_record_id_ba9c835a0e"
    t.index ["record_type", "record_id", "other_record_id"], name: "index_merge_suggestions_on_pair", unique: true
    t.index ["state"], name: "index_merge_suggestions_on_state"
  end

  create_table "merges", force: :cascade do |t|
    t.string "kept_type", null: false
    t.integer "kept_id", null: false
    t.string "other_type", null: false
    t.integer "other_id", null: false
    t.boolean "automatic", default: false, null: false
    t.integer "email_id"
    t.json "journal", default: {}, null: false
    t.string "state", default: "merged", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "caused_by_id"
    t.index ["caused_by_id"], name: "index_merges_on_caused_by_id"
    t.index ["email_id"], name: "index_merges_on_email_id"
    t.index ["kept_type", "kept_id"], name: "index_merges_on_kept"
    t.index ["other_type", "other_id"], name: "index_merges_on_other"
  end

  create_table "opportunities", force: :cascade do |t|
    t.string "stage", null: false
    t.integer "company_id"
    t.integer "agency_id"
    t.string "role_title"
    t.string "role_level"
    t.string "role_location"
    t.string "role_remote"
    t.string "role_employment_type"
    t.string "role_compensation"
    t.string "role_posting_url"
    t.text "role_other_details"
    t.text "offer_note"
    t.text "notes"
    t.integer "merged_into_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["agency_id"], name: "index_opportunities_on_agency_id"
    t.index ["company_id"], name: "index_opportunities_on_company_id"
    t.index ["merged_into_id"], name: "index_opportunities_on_merged_into_id"
    t.index ["stage"], name: "index_opportunities_on_stage"
  end

  create_table "opportunity_emails", force: :cascade do |t|
    t.integer "opportunity_id", null: false
    t.integer "email_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_id"], name: "index_opportunity_emails_on_email_id"
    t.index ["opportunity_id", "email_id"], name: "index_opportunity_emails_on_opportunity_id_and_email_id", unique: true
    t.index ["opportunity_id"], name: "index_opportunity_emails_on_opportunity_id"
  end

  create_table "organization_domains", force: :cascade do |t|
    t.string "organization_type", null: false
    t.integer "organization_id", null: false
    t.string "domain", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["domain"], name: "index_organization_domains_on_domain", unique: true
    t.index ["organization_type", "organization_id"], name: "index_organization_domains_on_organization"
  end

  create_table "owner_profiles", force: :cascade do |t|
    t.string "linkedin_url", null: false
    t.string "slug", null: false
    t.string "name"
    t.string "headline"
    t.string "location"
    t.string "current_title"
    t.string "current_company_name"
    t.string "current_company_linkedin_url"
    t.string "status", default: "looking_up", null: false
    t.string "failure_reason"
    t.datetime "looked_up_at"
    t.json "raw"
    t.binary "photo"
    t.string "photo_content_type"
    t.boolean "singleton", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["singleton"], name: "index_owner_profiles_on_singleton", unique: true
  end

  create_table "participants", force: :cascade do |t|
    t.integer "contact_id", null: false
    t.integer "opportunity_id", null: false
    t.string "part", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "by_hand", default: false, null: false
    t.index ["contact_id"], name: "index_participants_on_contact_id"
    t.index ["opportunity_id", "contact_id", "part"], name: "index_participants_on_opportunity_id_and_contact_id_and_part", unique: true
    t.index ["opportunity_id"], name: "index_participants_on_opportunity_id"
  end

  create_table "possible_matches", force: :cascade do |t|
    t.integer "contact_id", null: false
    t.string "linkedin_url", null: false
    t.string "slug", null: false
    t.string "name"
    t.string "headline"
    t.string "location"
    t.string "photo_url"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id", "linkedin_url"], name: "index_possible_matches_on_contact_id_and_linkedin_url", unique: true
    t.index ["contact_id"], name: "index_possible_matches_on_contact_id"
  end

  create_table "rejected_linkedin_urls", force: :cascade do |t|
    t.integer "contact_id", null: false
    t.string "linkedin_url", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id", "linkedin_url"], name: "index_rejected_linkedin_urls_on_contact_id_and_linkedin_url", unique: true
    t.index ["contact_id"], name: "index_rejected_linkedin_urls_on_contact_id"
  end

  create_table "settings", force: :cascade do |t|
    t.text "anthropic_api_key"
    t.text "openai_api_key"
    t.text "gemini_api_key"
    t.string "llm_model", default: "claude-haiku-5-5", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "applied_quiet_days", default: 30, null: false
    t.integer "screening_quiet_days", default: 14, null: false
    t.integer "interviewing_quiet_days", default: 14, null: false
    t.integer "offer_quiet_days", default: 10, null: false
    t.string "time_zone", default: "Eastern Time (US & Canada)", null: false
    t.string "brandfetch_client_id"
    t.json "setup_steps", default: {}, null: false
    t.string "setup_step"
    t.datetime "setup_finished_at"
    t.boolean "demo_loaded", default: false, null: false
    t.string "anthropic_key_failure"
    t.string "anthropic_key_can_search"
    t.string "openai_key_failure"
    t.string "openai_key_can_search"
    t.string "gemini_key_failure"
    t.string "gemini_key_can_search"
    t.datetime "setup_finish_later_at"
    t.string "time_zone_before_demo"
    t.text "apify_api_key"
    t.string "apify_key_failure"
    t.boolean "apify_search_everyone_due", default: false, null: false
    t.boolean "sure_duplicates_due", default: false, null: false
  end

  create_table "stage_changes", force: :cascade do |t|
    t.integer "opportunity_id", null: false
    t.string "from_stage"
    t.string "to_stage", null: false
    t.datetime "changed_at", null: false
    t.string "cause", null: false
    t.integer "email_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email_id"], name: "index_stage_changes_on_email_id"
    t.index ["opportunity_id"], name: "index_stage_changes_on_opportunity_id"
  end

  create_table "suggested_changes", force: :cascade do |t|
    t.string "record_type", null: false
    t.integer "record_id", null: false
    t.string "field_name", null: false
    t.text "proposed_value"
    t.integer "email_id"
    t.string "state", default: "open", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "merge_id"
    t.text "replaced_value"
    t.index ["email_id"], name: "index_suggested_changes_on_email_id"
    t.index ["merge_id"], name: "index_suggested_changes_on_merge_id"
    t.index ["record_type", "record_id", "state"], name: "index_suggested_changes_on_record_type_and_record_id_and_state"
    t.index ["record_type", "record_id"], name: "index_suggested_changes_on_record"
  end

  add_foreign_key "agencies", "agencies", column: "merged_into_id"
  add_foreign_key "companies", "companies", column: "merged_into_id"
  add_foreign_key "company_profiles", "companies"
  add_foreign_key "contact_addresses", "contacts"
  add_foreign_key "contact_profiles", "contacts"
  add_foreign_key "contacts", "contacts", column: "merged_into_id"
  add_foreign_key "emails", "inboxes"
  add_foreign_key "extractions", "emails"
  add_foreign_key "extractions", "opportunities"
  add_foreign_key "flags", "emails"
  add_foreign_key "follow_ups", "emails"
  add_foreign_key "follow_ups", "emails", column: "closed_by_email_id"
  add_foreign_key "follow_ups", "interviews"
  add_foreign_key "follow_ups", "opportunities"
  add_foreign_key "interview_contacts", "contacts"
  add_foreign_key "interview_contacts", "interviews"
  add_foreign_key "interviewer_briefs", "contact_profiles"
  add_foreign_key "interviewer_briefs", "interviews"
  add_foreign_key "interviews", "opportunities"
  add_foreign_key "linkedin_searches", "contacts"
  add_foreign_key "mailbox_cursors", "inboxes"
  add_foreign_key "merge_suggestions", "emails"
  add_foreign_key "merges", "emails"
  add_foreign_key "merges", "merges", column: "caused_by_id"
  add_foreign_key "opportunities", "agencies"
  add_foreign_key "opportunities", "companies"
  add_foreign_key "opportunities", "opportunities", column: "merged_into_id"
  add_foreign_key "opportunity_emails", "emails"
  add_foreign_key "opportunity_emails", "opportunities"
  add_foreign_key "participants", "contacts"
  add_foreign_key "participants", "opportunities"
  add_foreign_key "possible_matches", "contacts"
  add_foreign_key "rejected_linkedin_urls", "contacts"
  add_foreign_key "stage_changes", "emails"
  add_foreign_key "stage_changes", "opportunities"
  add_foreign_key "suggested_changes", "emails"
  add_foreign_key "suggested_changes", "merges"
end
