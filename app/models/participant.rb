# A Contact's part in one Opportunity. Being given the hiring manager part, or any part in an
# Opportunity at Interviewing, can make them due a search for Possible matches (contact profiles
# spec, section 4).
#
# The owner can set a Contact's parts on an Opportunity by hand, when email gave them a wrong one
# (Opportunity#set_parts_by_hand!). That locks them (by_hand): email adds no other part for that
# Contact there until the owner unlocks them.
class Participant < ApplicationRecord
  PARTS = { recruiter: "recruiter", hiring_manager: "hiring_manager", interviewer: "interviewer" }.freeze

  belongs_to :contact
  belongs_to :opportunity

  enum :part, PARTS, validate: true

  validates :contact_id, uniqueness: { scope: [ :opportunity_id, :part ] }

  after_create_commit -> { LinkedinSearch.start_if_due(contact) }, if: -> { hiring_manager? || opportunity.stage == "interviewing" }

  # Recruiter, then Hiring manager, then Interviewer, as the parts are listed in PARTS.
  scope :in_part_order, -> { in_order_of(:part, PARTS.keys) }

  # Whether the owner has set contact's parts on opportunity by hand, so email adds none.
  def self.locked?(contact:, opportunity:) = exists?(contact:, opportunity:, by_hand: true)
end
