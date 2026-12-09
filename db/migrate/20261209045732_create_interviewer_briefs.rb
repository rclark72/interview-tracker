# Interviewer briefs (docs/contact-profiles-spec.md section 7): one per Interview per Contact,
# built from that Contact's Contact profile and deleted with it.
class CreateInterviewerBriefs < ActiveRecord::Migration[8.1]
  def change
    create_table :interviewer_briefs do |t|
      t.references :interview, null: false, foreign_key: true, index: false
      t.references :contact_profile, null: false, foreign_key: true
      t.string :status
      t.json :content
      t.string :model
      t.datetime :written_at
      t.timestamps
    end
    add_index :interviewer_briefs, %i[interview_id contact_profile_id], unique: true,
                                         name: "index_interviewer_briefs_on_interview_and_contact_profile"
  end
end
