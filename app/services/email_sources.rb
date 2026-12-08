# Fetches the full source of stored Emails from their Inbox, read-only, and keeps it on each
# Email. Sync stores headers only; this runs for the Emails that need their text.
class EmailSources
  def self.fetch(emails, **options)
    new(**options).fetch(emails)
  end

  # connect: ->(inbox, &block) { yields a logged-in Net::IMAP-like connection }
  def initialize(connect: Imap::Session.method(:open))
    @connect = connect
  end

  # Returns the Emails whose source is now stored.
  def fetch(emails)
    emails.reject(&:raw_source?).group_by(&:inbox).flat_map do |inbox, inbox_emails|
      @connect.call(inbox) do |imap|
        inbox_emails.group_by(&:mailbox).flat_map do |mailbox, mailbox_emails|
          box = Imap::ReadOnlyMailbox.new(imap).open(mailbox)
          mailbox_emails.select { |email| fetch_one(box, email) }
        end
      end
    end
  end

  private

  def fetch_one(box, email)
    uid = current_uid(box, email)
    raw = uid && box.raw(uid)
    return false unless raw

    email.update!(raw_source: raw.to_s.dup.force_encoding(Encoding::UTF_8).scrub,
                  uidvalidity: box.uidvalidity, uid:)
  end

  # A UID is only good within its UIDVALIDITY; after a change, find the message by Message-ID.
  def current_uid(box, email)
    return email.uid if email.uidvalidity == box.uidvalidity

    box.uids_with_message_id(email.message_id).first
  end
end
