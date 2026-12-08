# One of the owner's mail accounts, read over IMAP with an app password. Reading never changes
# anything on the server (see Imap::ReadOnlyMailbox). The owner can have any number, several from
# one provider; each is known by its address.
class Inbox < ApplicationRecord
  # How each provider is read. Gmail's All Mail already holds every folder, sent mail included.
  # Everywhere else INBOX, Sent and Archive are read: Sent and Archive as the server names them
  # (special-use flags), else by the name given here when the server has that folder. Providers
  # without a thread id group Conversations by reply headers. Proton Mail is read through Bridge
  # on this Mac, which serves IMAP on localhost with a self-signed certificate. A warning is shown
  # before the fields when an account may not be able to connect at all (onboarding spec section 5).
  PROVIDERS = {
    "gmail" => {
      name: "Gmail", host: "imap.gmail.com", all_mail: "[Gmail]/All Mail",
      message_attr: "X-GM-MSGID", thread_attr: "X-GM-THRID",
      app_password_url: "https://myaccount.google.com/apppasswords",
      warning: "Work and school Google accounts often block app passwords, and only your admin can change that. " \
               "Accounts that sign in only with a security key, or use Advanced Protection, have no App passwords page " \
               "and need another Inbox."
    },
    "fastmail" => {
      name: "Fastmail", host: "imap.fastmail.com", sent: "Sent", archive: "Archive", thread_attr: "THREADID",
      app_password_url: "https://www.fastmail.help/hc/articles/360058752854",
      warning: "Fastmail Basic plans can't read mail over IMAP, so they can't be an Inbox here."
    },
    "yahoo" => {
      name: "Yahoo", host: "imap.mail.yahoo.com", sent: "Sent", archive: "Archive",
      app_password_url: "https://help.yahoo.com/kb/SLN15241.html"
    },
    "aol" => {
      name: "AOL", host: "imap.aol.com", sent: "Sent", archive: "Archive",
      app_password_url: "https://help.aol.com/articles/Create-and-manage-app-password"
    },
    "icloud" => {
      name: "iCloud", host: "imap.mail.me.com", sent: "Sent Messages", archive: "Archive",
      app_password_url: "https://support.apple.com/102654"
    },
    "zoho" => {
      name: "Zoho", host: "imap.zoho.com", sent: "Sent", archive: "Archive",
      app_password_url: "https://help.zoho.com/portal/en/kb/articles/mfa-application-specific-passwords"
    },
    "proton" => {
      name: "Proton Mail (Bridge)", host: "127.0.0.1", port: 1143, security: "starttls", sent: "Sent", archive: "Archive",
      app_password_url: "https://proton.me/support/mail/bridge/introduction-bridge",
      note: "Bridge must be running on this Mac. Paste the password Bridge shows for this address, not your Proton password."
    },
    "other" => {
      name: "Other IMAP server", sent: "Sent", archive: "Archive",
      note: "Use the server, port and app password your mail provider gives for IMAP."
    }
  }.freeze
  PORT = 993
  # What the owner types for Other IMAP server; every other provider's come from PROVIDERS.
  SERVER_FIELDS = %i[host port security login sent_mailbox].freeze
  SECURITIES = { "tls" => "TLS", "starttls" => "STARTTLS" }.freeze
  PROVIDER_NAMES = PROVIDERS.transform_values { _1[:name] }.freeze
  # not_set_up: no password yet, or a new one not yet tried. failing: the server refused the
  # login, so the Inbox is not polled until a new password is saved or Test connection succeeds.
  STATUSES = { connected: "connected", failing: "failing", not_set_up: "not_set_up" }.freeze

  has_many :mailbox_cursors, dependent: :destroy
  has_many :emails, dependent: :restrict_with_error

  enum :provider, PROVIDERS.keys.index_by(&:itself), validate: true
  enum :status, STATUSES, validate: true

  encrypts :app_password

  normalizes :address, with: ->(address) { ContactAddress.normalize(address) }
  normalizes :app_password, with: ->(password) { password.delete(" ") }

  validates :address, presence: true, uniqueness: true
  validate :address_kept_once_mail_is_stored, on: :update
  validate :provider_kept, on: :update
  validate :server_kept_once_mail_is_stored, on: :update
  with_options if: :other? do
    validates :host, presence: true
    validates :port, numericality: { only_integer: true, in: 1..65_535 }
    validates :security, inclusion: { in: SECURITIES.keys }
  end

  normalizes :host, with: ->(host) { host.strip.downcase }
  normalizes :login, :sent_mailbox, with: ->(value) { value.strip }
  after_initialize { self.security ||= "tls" if new_record? && other? }

  # The very first Backfill's end is kept; backfilled_at moves with every later Backfill.
  before_save { self.first_backfilled_at ||= backfilled_at }

  # A new password clears a failure: the Inbox is tried again on the next poll.
  before_save :reset_status, if: :will_save_change_to_app_password?

  # Compares the stored ciphertext, never the password, so it works even if the encryption keys
  # were lost: the banners and the poll still run.
  scope :with_password, -> { where("app_password IS NOT NULL AND app_password != ''") }
  # Inboxes whose first 2-month backfill has finished (see InboxPoll).
  scope :backfilled, -> { where.not(backfilled_at: nil) }
  # Inboxes the tracker has read mail from: a folder read, a Backfill finished or an Email stored.
  scope :with_mail_read, lambda {
    where(id: MailboxCursor.select(:inbox_id)).or(where.not(first_backfilled_at: nil)).or(where(id: Email.select(:inbox_id)))
  }
  scope :paused, -> { where.not(paused_at: nil) }
  scope :unpaused, -> { where(paused_at: nil) }
  # The Inboxes a poll reads: those with a password whose login wasn't refused, unless Paused.
  scope :pollable, -> { unpaused.with_password.where.not(status: :failing) }
  # Login refused, and worth telling the owner about: a Paused Inbox is never reported as failing.
  scope :reported_failing, -> { unpaused.failing }
  # Backfilled Inboxes whose owner hasn't yet been asked to skim the senders of their Filtered
  # emails, and that have some. Asked once per Inbox, after the Backfill of a newly added one.
  scope :awaiting_senders_prompt, lambda {
    backfilled.where(filtered_senders_prompted_at: nil).where(id: Email.filtered.select(:inbox_id))
  }

  # Dismisses the senders prompt for every Inbox it was showing for.
  def self.senders_prompted!
    awaiting_senders_prompt.update_all(filtered_senders_prompted_at: Time.current)
  end

  # The Inboxes Settings and the banners show. While the Demo runs, an Inbox with no mail read,
  # left from an unfinished setup, is hidden (onboarding spec, section 8).
  def self.shown = Setting.current.demo_loaded? ? with_mail_read : all

  # The one the setup checklist's First Inbox step shows.
  def self.last_added = order(:id).last

  # The one setup's Finish starts reading and names. Without one, Finish is blocked.
  def self.last_connected = connected.order(:id).last

  # The Inboxes a poll reads now, in order: none until setup finishes, as no mail is read before
  # Start reading my mail (onboarding spec, section 6), nor while the Demo runs (section 8), then
  # the pollable ones.
  def self.to_poll = Setting.current.reads_mail? ? pollable.order(:id) : none

  def provider_name = PROVIDER_NAMES.fetch(provider)

  # The incoming mail its first Backfill brought in: everything until that Backfill ends, then what
  # had come by then.
  def first_backfill_emails
    first_backfilled_at? ? emails.incoming.where(created_at: ..first_backfilled_at) : emails.incoming
  end

  # A Gmail Inbox at the owner's work or school: its Google admin decides whether app passwords work.
  def google_workspace? = gmail? && !address.to_s.downcase.end_with?("@gmail.com", "@googlemail.com")
  def security_name = SECURITIES.fetch(security)

  def paused? = paused_at?

  # Removable only while no mail has been read from it; after that it can only be Paused.
  def removable? = persisted? && !emails.exists?

  def pause!
    update!(paused_at: Time.current) unless paused?
  end

  # Catches up on the mail that arrived while Paused, at most a Backfill's worth, read as a
  # Backfill: the cursors go, so the next poll scans by date (InboxSync), and the Backfill window
  # opens now and closes when that poll finishes (InboxPoll).
  def resume!
    return unless paused?

    transaction do
      mailbox_cursors.destroy_all
      # The senders prompt is for a newly added Inbox only.
      update!(paused_at: nil, backfill_from: Time.current, backfilled_at: nil,
              filtered_senders_prompted_at: filtered_senders_prompted_at || Time.current)
    end
  end

  # Whether an Email of this Inbox came in with a Backfill, judged by when it was stored.
  def backfilled_email?(email)
    (backfill_from.nil? || email.created_at >= backfill_from) && (backfilled_at.nil? || email.created_at <= backfilled_at)
  end

  # Checks for a saved password without decrypting it, so pages still render if the
  # encryption keys were lost.
  def password_saved? = app_password_before_type_cast.present?

  # Empty for a provider that failed validation, so the form can show its errors.
  def config = PROVIDERS.fetch(provider) { {} }

  def host = other? ? self[:host] : config[:host]
  def port = other? ? self[:port] : config.fetch(:port, PORT)
  def security = other? ? self[:security] : config.fetch(:security, "tls")
  def starttls? = security == "starttls"
  def login_name = (other? && login.presence) || address
  def message_attr = config[:message_attr]
  def thread_attr = config[:thread_attr]
  def app_password_url = config[:app_password_url]
  def provider_note = config[:note]

  # Bridge's certificate is self-signed, so it is trusted only for Proton on this Mac.
  def self_signed_ok? = proton? && %w[127.0.0.1 localhost ::1].include?(host)

  # Every folder read, in order. Gmail's All Mail holds them all.
  def mailboxes
    return [ config[:all_mail] ] if config[:all_mail]

    [ "INBOX", sent_folder, archive_folder ].compact.uniq
  end

  # Typed by the owner for Other IMAP server; else as the server names it; else the usual name.
  def sent_folder
    (sent_mailbox.presence if other?) || special_mailboxes.fetch("sent", config[:sent])
  end

  # Read only once the server is known to have it.
  def archive_folder = special_mailboxes["archive"]

  def sent_mailbox?(mailbox)
    !config[:all_mail] && mailbox == sent_folder
  end

  # Records the Sent and Archive folders from the server's folder list: names with their
  # special-use flags (RFC 6154). Without flags, the usual name counts when the server has it.
  def learn_special_mailboxes!(folders)
    return if config[:all_mail]

    names = folders.map(&:first)
    found = { "sent" => [ :Sent, config[:sent] ], "archive" => [ :Archive, config[:archive] ] }.to_h do |key, (flag, usual)|
      flagged = folders.find { |_name, flags| flags.include?(flag) }&.first
      [ key, flagged || (usual if names.include?(usual)) ]
    end
    found.compact!
    update!(special_mailboxes: found) unless found == special_mailboxes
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

  private

  def reset_status
    self.status = :not_set_up
    self.last_error = nil
  end

  # Stored Emails, cursors and sent-mail detection all belong to this address.
  def address_kept_once_mail_is_stored
    errors.add(:address, "can't change once mail has been read from it") if address_changed? && emails.exists?
  end

  # Stored mail points at UIDs on this server. To move to another server the owner adds an Inbox.
  def server_kept_once_mail_is_stored
    return unless other? && emails.exists?

    %i[host port login].each { errors.add(_1, "can't change once mail has been read from it") if public_send(:"#{_1}_changed?") }
  end

  # To switch provider the owner adds another Inbox.
  def provider_kept
    errors.add(:provider, "can't change") if provider_changed?
  end
end
