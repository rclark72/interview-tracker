# One of the owner's mail accounts, read over IMAP with an app password. Reading never changes
# anything on the server (see Imap::ReadOnlyMailbox). The owner can have any number, several from
# one provider; each is known by its address.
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
  PROVIDER_NAMES = { "gmail" => "Gmail", "fastmail" => "Fastmail" }.freeze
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

  # A new password clears a failure: the Inbox is tried again on the next poll.
  before_save :reset_status, if: :will_save_change_to_app_password?

  # Compares the stored ciphertext, never the password, so it works even if the encryption keys
  # were lost: the banners and the poll still run.
  scope :with_password, -> { where("app_password IS NOT NULL AND app_password != ''") }
  # Inboxes whose first 2-month backfill has finished (see InboxPoll).
  scope :backfilled, -> { where.not(backfilled_at: nil) }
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

  def provider_name = PROVIDER_NAMES.fetch(provider)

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

  private

  def reset_status
    self.status = :not_set_up
    self.last_error = nil
  end

  # Stored Emails, cursors and sent-mail detection all belong to this address.
  def address_kept_once_mail_is_stored
    errors.add(:address, "can't change once mail has been read from it") if address_changed? && emails.exists?
  end

  # To switch provider the owner adds another Inbox.
  def provider_kept
    errors.add(:provider, "can't change") if provider_changed?
  end
end
