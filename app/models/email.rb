# A message from one of the owner's Inboxes, stored by InboxSync with its headers; the raw
# source arrives on request (EmailSources). Relates to any number of Opportunities, including
# none. Emails of one conversation share a thread_key: Gmail's thread id, Fastmail's THREADID,
# or else the first Message-ID in References. EmailPreparer saves the text the LLM is given.
# prefilter_rule names the Prefilter rule that passed or stopped it.
class Email < ApplicationRecord
  DIRECTIONS = { incoming: "incoming", sent: "sent" }.freeze
  PROCESSING_STATES = { unprocessed: "unprocessed", checked: "checked", filtered: "filtered" }.freeze

  belongs_to :inbox
  has_many :opportunity_emails, dependent: :destroy
  has_many :opportunities, through: :opportunity_emails
  has_many :stage_changes, dependent: :nullify
  has_many :extractions, dependent: :destroy
  has_many :flags, dependent: :destroy
  has_many :suggested_changes, dependent: :destroy
  # The Follow-ups read from it and closed by it stay in their Opportunity's timeline if it goes.
  has_many :follow_ups, dependent: :nullify
  has_many :closed_follow_ups, class_name: "FollowUp", foreign_key: :closed_by_email_id, inverse_of: :closed_by_email,
                               dependent: :nullify

  enum :direction, DIRECTIONS, validate: true
  enum :processing_state, PROCESSING_STATES, validate: true

  normalizes :from_address, with: ->(address) { ContactAddress.normalize(address) }

  validates :message_id, presence: true, uniqueness: true
  validates :from_address, :sent_at, :mailbox, :uidvalidity, :uid, :thread_key, presence: true
  validates :relevant, inclusion: { in: [ true, false ] }, if: :checked?
  # A Filtered email keeps its headers and the prefilter rule that stopped it, never a body.
  validates :prefilter_rule, presence: true, if: :filtered?
  validates :raw_source, absence: true, if: :filtered?

  # Every Email of this one's thread in the same Inbox, oldest first, this one included.
  def thread
    Email.where(inbox_id:, thread_key:).order(:sent_at)
  end

  # When it was sent, in the zone its Date header gave.
  def local_sent_at
    sent_at.getlocal(time_zone_offset.presence || "+00:00")
  rescue ArgumentError
    sent_at.utc
  end

  # Its original in Gmail's web app, found by Gmail's own message id. Fastmail has no such link.
  def gmail_url
    return unless inbox.gmail? && gm_msgid.to_s.match?(/\A\d+\z/)

    "https://mail.google.com/mail/u/#{ERB::Util.url_encode(inbox.address)}/#all/#{gm_msgid.to_i.to_s(16)}"
  end

  # A checked Email that relates to no Opportunity.
  def lookalike?
    checked? && relevant == false
  end

  # Its To and Cc addresses, normalised as ContactAddress keeps them.
  def recipient_addresses
    [ *to_addresses, *cc_addresses ].map { ContactAddress.normalize(_1) }
  end

  def from_domain
    from_address.split("@", 2).last
  end
end
