class InterviewContact < ApplicationRecord
  belongs_to :interview
  belongs_to :contact

  validates :contact_id, uniqueness: { scope: :interview_id }
end
