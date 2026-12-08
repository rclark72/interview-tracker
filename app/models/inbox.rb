# One of the owner's mail accounts, read over IMAP with an app password. Reading never changes
# anything on the server (see Imap::ReadOnlyMailbox).
class Inbox < ApplicationRecord
  # How each provider is read. Gmail's All Mail already holds sent mail; Fastmail keeps it apart.
  PROVIDERS = {
    "gmail" => {
      host: "imap.gmail.com", mailboxes: [ "[Gmail]/All Mail" ], sent_mailboxes: [],
      message_attr: "X-GM-MSGID", thread_attr: "X-GM-THRID"
    },
    "fastmail" => {
      host: "imap.fastmail.com", mailboxes: [ "INBOX", "Sent" ], sent_mailboxes: [ "Sent" ],
      message_attr: nil, thread_attr: "THREADID"
    }
  }.freeze
  PORT = 993
  STATUSES = { connected: "connected", failing: "failing", not_set_up: "not_set_up" }.freeze

  has_many :mailbox_cursors, dependent: :destroy
  has_many :emails, dependent: :restrict_with_error

  enum :provider, PROVIDERS.keys.index_by(&:itself), validate: true
  enum :status, STATUSES, validate: true

  encrypts :app_password

  normalizes :address, with: ->(address) { ContactAddress.normalize(address) }
  normalizes :app_password, with: ->(password) { password.delete(" ") }

  validates :address, presence: true, uniqueness: true

  def host = PROVIDERS.fetch(provider)[:host]
  def port = PORT
  def mailboxes = PROVIDERS.fetch(provider)[:mailboxes]
  def message_attr = PROVIDERS.fetch(provider)[:message_attr]
  def thread_attr = PROVIDERS.fetch(provider)[:thread_attr]

  def sent_mailbox?(mailbox)
    PROVIDERS.fetch(provider)[:sent_mailboxes].include?(mailbox)
  end

  def cursor_for(mailbox)
    mailbox_cursors.find_by(mailbox:)
  end

  def connected!
    update!(status: :connected, last_error: nil)
  end

  def failing!(error)
    update!(status: :failing, last_error: error.to_s.truncate(1_000))
  end
end
