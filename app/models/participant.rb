# A Contact's part in one Opportunity.
class Participant < ApplicationRecord
  PARTS = { recruiter: "recruiter", hiring_manager: "hiring_manager", interviewer: "interviewer" }.freeze

  belongs_to :contact
  belongs_to :opportunity

  enum :part, PARTS, validate: true

  validates :contact_id, uniqueness: { scope: [ :opportunity_id, :part ] }

  # Recruiter, then Hiring manager, then Interviewer, as the parts are listed in PARTS.
  scope :in_part_order, -> { in_order_of(:part, PARTS.keys) }
end
