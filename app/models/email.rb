# A message from one of the owner's Inboxes. Relates to any number of Opportunities, including
# none. The Inbox link, raw source and prepared text arrive with the slices that read and
# prepare mail.
class Email < ApplicationRecord
  DIRECTIONS = { incoming: "incoming", sent: "sent" }.freeze
  PROCESSING_STATES = { unprocessed: "unprocessed", checked: "checked", filtered: "filtered" }.freeze

  has_many :opportunity_emails, dependent: :destroy
  has_many :opportunities, through: :opportunity_emails
  has_many :stage_changes, dependent: :nullify

  enum :direction, DIRECTIONS, validate: true
  enum :processing_state, PROCESSING_STATES, validate: true

  normalizes :from_address, with: ->(address) { ContactAddress.normalize(address) }

  validates :message_id, presence: true, uniqueness: true
  validates :from_address, :sent_at, presence: true
  validates :relevant, inclusion: { in: [ true, false ] }, if: :checked?

  # A checked Email that relates to no Opportunity.
  def lookalike?
    checked? && relevant == false
  end

  def from_domain
    from_address.split("@", 2).last
  end
end
