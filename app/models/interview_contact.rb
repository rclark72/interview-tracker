# A Contact on an Interview. Being put on one can make them due a search for Possible matches
# (contact profiles spec, section 4).
class InterviewContact < ApplicationRecord
  belongs_to :interview
  belongs_to :contact

  validates :contact_id, uniqueness: { scope: :interview_id }

  after_create_commit -> { LinkedinSearch.start_if_due(contact) }
end
