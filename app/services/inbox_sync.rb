# Reads new mail from one Inbox and stores each message as an Email, headers only. Bodies are
# fetched later, on request (EmailSources).
#
# Each mailbox keeps a (uidvalidity, last_uid) cursor. With a valid cursor only UIDs above
# last_uid are fetched. With no cursor, or after the server changed UIDVALIDITY, a date-based
# SINCE scan runs instead: the 2-month backfill on the first sync, or from the newest stored
# Email after a UIDVALIDITY change or when a Paused Inbox resumes, never more than 2 months back.
# Each sync first asks the server which folders are Sent and Archive (Inbox#mailboxes). Messages already stored are recognised by X-GM-MSGID and
# Message-ID, so a re-scan never duplicates them.
#
# A refused login marks the Inbox failing, and it stays failing until the owner saves a new
# password or Test connection succeeds. A network error only records the error: the next poll
# tries again.
class InboxSync
  BACKFILL = 2.months
  # IMAP SINCE has whole-day granularity and ignores zones: start a day early.
  RESCAN_OVERLAP = 1.day

  Result = Data.define(:created, :error) do
    def ok? = error.nil?
  end

  def self.call(inbox, **options)
    new(inbox, **options).call
  end

  # connect: ->(inbox, &block) { yields a logged-in Net::IMAP-like connection }
  def initialize(inbox, connect: Imap::Session.method(:open), today: Date.current)
    @inbox = inbox
    @connect = connect
    @today = today
  end

  def call
    created = 0
    @connect.call(@inbox) do |imap|
      @inbox.learn_special_mailboxes!(Imap::ReadOnlyMailbox.new(imap).folders)
      open_backfill_for_new_folders
      @inbox.mailboxes.each { |mailbox| created += sync_mailbox(imap, mailbox) }
    end
    @inbox.connected!
    Result.new(created:, error: nil)
  rescue Imap::Session::LoginRefused => error
    @inbox.failing!(error.message)
    Result.new(created:, error:)
  rescue *Imap::Session::NETWORK_ERRORS => error
    @inbox.update!(last_error: error.message.truncate(1_000))
    Result.new(created:, error:)
  end

  private

  # A folder read for the first time after the Inbox's Backfill, such as an Archive the server
  # only now names, brings in up to 2 months of old mail: that read is a Backfill too, finished
  # by InboxPoll.
  def open_backfill_for_new_folders
    return unless @inbox.backfilled_at?
    return if @inbox.mailboxes.all? { @inbox.cursor_for(_1) }

    @inbox.update!(backfill_from: Time.current, backfilled_at: nil)
  end

  def sync_mailbox(imap, mailbox)
    box = Imap::ReadOnlyMailbox.new(imap, extra_attrs: [ @inbox.message_attr, @inbox.thread_attr ]).open(mailbox)
    cursor = @inbox.mailbox_cursors.find_or_initialize_by(mailbox:)
    cursor_valid = cursor.persisted? && cursor.valid_for?(box.uidvalidity)
    uids = cursor_valid ? box.uids_after(cursor.last_uid) : box.uids_since(scan_since(mailbox))

    created = 0
    box.each_header(uids) { |message| created += 1 if store(box, message) }

    last_uid = [ uids.max.to_i, box.uidnext.to_i - 1, (cursor.last_uid if cursor_valid).to_i ].max
    cursor.update!(uidvalidity: box.uidvalidity, last_uid:)
    created
  end

  def scan_since(mailbox)
    newest = @inbox.emails.where(mailbox:).maximum(:sent_at)
    # Never further back than a Backfill, which also bounds the catch-up after a Paused Inbox resumes.
    [ newest ? newest.to_date - RESCAN_OVERLAP : nil, @today - BACKFILL ].compact.max
  end

  # Returns true when a new Email was stored.
  def store(box, message)
    headers = EmailHeaders.new(message[:header])
    gm_msgid = @inbox.message_attr && message[:attrs][@inbox.message_attr]
    message_id = headers.message_id || headers.fallback_message_id

    if (existing = find_existing(gm_msgid, message_id))
      relocate(existing, box, message[:uid])
      return false
    end

    @inbox.emails.create!(**email_attributes(headers, message, box.mailbox), message_id:, gm_msgid:,
                          mailbox: box.mailbox, uidvalidity: box.uidvalidity, uid: message[:uid])
    true
  end

  def find_existing(gm_msgid, message_id)
    (gm_msgid && @inbox.emails.find_by(gm_msgid:)) || Email.find_by(message_id:)
  end

  # Keeps an Email's server location current after a UIDVALIDITY change, so its body can still
  # be fetched. A copy in another mailbox or Inbox leaves the stored one where it was.
  def relocate(email, box, uid)
    return unless email.inbox_id == @inbox.id && email.mailbox == box.mailbox

    email.update!(uidvalidity: box.uidvalidity, uid:)
  end

  def email_attributes(headers, message, mailbox)
    from = headers.from
    sent_at = headers.date || internal_date(message[:internal_date]) || Time.current
    thread_id = @inbox.thread_attr && message[:attrs][@inbox.thread_attr]

    {
      from_address: from[:address], from_name: from[:name],
      to_addresses: headers.to, cc_addresses: headers.cc,
      subject: headers.subject, sent_at:, time_zone_offset: headers.date&.zone,
      in_reply_to: headers.in_reply_to, references_header: headers.references.join(" ").presence,
      gm_thrid: (thread_id if @inbox.gmail?),
      thread_key: thread_id.presence || headers.thread_root || headers.fallback_message_id,
      direction: sent?(mailbox, from[:address]) ? :sent : :incoming,
      bulk: headers.bulk?
    }
  end

  def sent?(mailbox, from_address)
    @inbox.sent_mailbox?(mailbox) || from_address == @inbox.address
  end

  def internal_date(value)
    value && DateTime.strptime(value, "%d-%b-%Y %H:%M:%S %z")
  rescue Date::Error
    nil
  end
end
