require "rails_helper"

RSpec.describe InboxSync do
  let(:today) { Date.new(2026, 12, 8) }
  let(:imap) { FakeImap.new }
  let(:gmail) { Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "abcd efgh") }
  let(:fastmail) { Inbox.create!(provider: :fastmail, address: "owner@fastmail.example", app_password: "x") }
  let(:all_mail) { "[Gmail]/All Mail" }

  def sync(inbox, server = imap)
    InboxSync.call(inbox, connect: ->(_inbox, &block) { block.call(server) }, today:)
  end

  def deliver(mailbox, message_id, at: Time.utc(2026, 12, 1, 10), attrs: {}, **header)
    imap.deliver(mailbox, header: mail_header(message_id:, date: at.rfc2822, **header), at:, attrs:)
  end

  def gmail_message(message_id, id:, thread: id, **options)
    deliver(all_mail, message_id, attrs: { "X-GM-MSGID" => id, "X-GM-THRID" => thread }, **options)
  end

  describe "the first sync" do
    it "backfills two months by date, headers only" do
      deliver(all_mail, "<old@acme>", at: Time.utc(2026, 9, 30))
      gmail_message("<new@acme>", id: 7, subject: "=?utf-8?Q?Caf=C3=A9_chat?=", cc: "Ann <Ann@Acme.example>",
                                      list_unsubscribe: "<mailto:u@acme.example>")

      result = sync(gmail)

      expect(result).to have_attributes(created: 1, ok?: true)
      expect(imap.calls).to include([ :uid_search, [ "SINCE", "08-Oct-2026" ] ])
      email = Email.sole
      expect(email).to have_attributes(
        inbox: gmail, message_id: "<new@acme>", gm_msgid: "7", gm_thrid: "7", subject: "Café chat",
        from_address: "jo@acme.example", to_addresses: [ "owner@home.example" ], cc_addresses: [ "ann@acme.example" ],
        sent_at: Time.utc(2026, 12, 1, 10), direction: "incoming", bulk: true, raw_source: nil,
        mailbox: all_mail, uidvalidity: 1, uid: 2, processing_state: "unprocessed"
      )
      expect(gmail.cursor_for(all_mail)).to have_attributes(uidvalidity: 1, last_uid: 2)
      expect(gmail.reload).to be_connected
    end

    it "moves the cursor past an empty backfill, so the next poll doesn't fetch the whole mailbox" do
      deliver(all_mail, "<old@acme>", at: Time.utc(2026, 1, 1))

      sync(gmail)

      expect(gmail.cursor_for(all_mail).last_uid).to eq(1)
      expect(Email.count).to eq(0)
    end
  end

  describe "a later sync" do
    before do
      gmail_message("<one@acme>", id: 1)
      sync(gmail)
      imap.calls.clear
    end

    it "fetches only the new UIDs" do
      gmail_message("<two@acme>", id: 2)

      expect(sync(gmail).created).to eq(1)
      expect(imap.calls).to include([ :uid_search, [ "UID", Net::IMAP::SequenceSet["2:*"] ] ])
      expect(imap.calls.select { _1.first == :uid_fetch }.map(&:second)).to eq([ [ 2 ] ])
      expect(gmail.cursor_for(all_mail).last_uid).to eq(2)
    end

    it "fetches nothing when no mail has arrived" do
      expect(sync(gmail).created).to eq(0)
      expect(imap.commands).not_to include(:uid_fetch)
      expect(gmail.cursor_for(all_mail).last_uid).to eq(1)
    end
  end

  it "re-scans by date after a UIDVALIDITY change, without duplicates" do
    gmail_message("<one@acme>", id: 1, at: Time.utc(2026, 11, 20, 9))
    gmail_message("<two@acme>", id: 2, at: Time.utc(2026, 12, 1, 9))
    sync(gmail)
    imap.renumber(all_mail)
    gmail_message("<three@acme>", id: 3, at: Time.utc(2026, 12, 2, 9))

    expect(sync(gmail).created).to eq(1)
    expect(imap.calls).to include([ :uid_search, [ "SINCE", "30-Nov-2026" ] ])
    expect(Email.order(:sent_at).pluck(:message_id, :uidvalidity, :uid)).to eq(
      [ [ "<one@acme>", 1, 1 ], [ "<two@acme>", 2, 1001 ], [ "<three@acme>", 2, 1002 ] ]
    )
    expect(gmail.cursor_for(all_mail)).to have_attributes(uidvalidity: 2, last_uid: 1002)
  end

  it "catches up on at most two months when a Paused Inbox resumes, without duplicates" do
    gmail_message("<before@acme>", id: 1, at: Time.utc(2026, 6, 1, 9))
    InboxSync.call(gmail, connect: ->(_inbox, &block) { block.call(imap) }, today: Date.new(2026, 6, 2))
    gmail.pause!
    gmail_message("<too-old@acme>", id: 2, at: Time.utc(2026, 9, 1, 9))
    gmail_message("<while-paused@acme>", id: 3, at: Time.utc(2026, 11, 1, 9))

    gmail.resume!
    expect(gmail.mailbox_cursors).to be_empty
    expect(gmail.reload).to have_attributes(backfilled_at: nil, backfill_from: be_present, paused?: false)

    expect(sync(gmail).created).to eq(1)
    expect(imap.calls).to include([ :uid_search, [ "SINCE", "08-Oct-2026" ] ])
    expect(Email.order(:sent_at).pluck(:message_id)).to eq(%w[<before@acme> <while-paused@acme>])
  end

  it "de-duplicates Gmail on X-GM-MSGID, even when the Message-ID is missing" do
    deliver(all_mail, nil, attrs: { "X-GM-MSGID" => 9, "X-GM-THRID" => 9 })
    sync(gmail)
    imap.renumber(all_mail)
    gmail.cursor_for(all_mail).destroy!

    expect(sync(gmail).created).to eq(0)
    expect(Email.sole).to have_attributes(gm_msgid: "9", message_id: start_with("<missing-"))
  end

  it "marks mail from the owner as sent and links a thread by Gmail's thread id" do
    gmail_message("<q@acme>", id: 1, subject: "Interview?")
    gmail_message("<a@gmail>", id: 2, thread: 1, from: "Owner <Owner@Gmail.example>", subject: "Re: Interview?")

    sync(gmail)

    question, answer = Email.order(:uid)
    expect(answer.direction).to eq("sent")
    expect(question.thread).to eq([ question, answer ])
  end

  describe "Fastmail" do
    it "reads INBOX and Sent, and links them by thread" do
      deliver("INBOX", "<q@acme>", attrs: { "THREADID" => "T1" })
      deliver("Sent", "<a@fm>", from: "owner@fastmail.example", attrs: { "THREADID" => "T1" },
                                in_reply_to: "<q@acme>", references: "<q@acme>", at: Time.utc(2026, 12, 1, 11))

      expect(sync(fastmail).created).to eq(2)
      expect(Email.pluck(:mailbox, :direction, :thread_key)).to contain_exactly(
        [ "INBOX", "incoming", "T1" ], [ "Sent", "sent", "T1" ]
      )
      expect(fastmail.mailbox_cursors.pluck(:mailbox)).to contain_exactly("INBOX", "Sent")
    end

    it "threads by References when the server has no THREADID" do
      server = FakeImap.new(unknown_attrs: [ "THREADID" ])
      server.deliver("INBOX", header: mail_header(message_id: "<q@acme>"))
      server.deliver("Sent", header: mail_header(message_id: "<a@fm>", from: "owner@fastmail.example",
                                                 references: "<q@acme>", date: "Tue, 1 Dec 2026 11:00:00 +0000"))

      sync(fastmail, server)

      expect(Email.find_by!(message_id: "<a@fm>").thread.pluck(:message_id)).to eq([ "<q@acme>", "<a@fm>" ])
    end
  end

  describe "providers without a thread id" do
    let(:icloud) { Inbox.create!(provider: :icloud, address: "owner@icloud.example", app_password: "x") }

    it "reads INBOX and the Sent and Archive folders the server names, grouping threads by reply headers" do
      server = FakeImap.new(mailboxes: [ "INBOX", "Sent Messages", "Archive", "Junk" ],
                            special_use: { "Sent Messages" => :Sent, "Archive" => :Archive, "Junk" => :Junk })
      server.deliver("INBOX", header: mail_header(message_id: "<ask@acme>", date: Time.utc(2026, 12, 1, 9).rfc2822))
      server.deliver("Sent Messages", header: mail_header(message_id: "<reply@me>", from: "owner@icloud.example",
                                                          in_reply_to: "<ask@acme>", references: "<ask@acme>",
                                                          date: Time.utc(2026, 12, 1, 10).rfc2822))
      server.deliver("Archive", header: mail_header(message_id: "<filed@acme>", date: Time.utc(2026, 11, 1, 9).rfc2822))

      sync(icloud, server)

      expect(icloud.reload.mailboxes).to eq([ "INBOX", "Sent Messages", "Archive" ])
      expect(server.calls.select { _1.first == :examine }.map(&:last)).to eq([ "INBOX", "Sent Messages", "Archive" ])
      expect(Email.find_by!(message_id: "<reply@me>")).to have_attributes(direction: "sent", thread_key: "<ask@acme>")
      expect(Email.find_by!(message_id: "<filed@acme>")).to have_attributes(mailbox: "Archive", direction: "incoming")
    end

    it "falls back on the usual folder names when the server flags none, and skips an Archive it doesn't have" do
      server = FakeImap.new(mailboxes: [ "INBOX", "Sent Messages" ])

      sync(icloud, server)

      expect(icloud.reload.mailboxes).to eq([ "INBOX", "Sent Messages" ])
    end
  end

  it "reads the first time a folder is read after the backfill as a Backfill of its own" do
    server = FakeImap.new(mailboxes: [ "INBOX", "Sent" ])
    sync(fastmail, server)
    fastmail.update!(backfilled_at: Time.current - 1.day)
    sync(fastmail, server)
    expect(fastmail.reload.backfilled_at).to be_present

    archived = FakeImap.new(mailboxes: [ "INBOX", "Sent", "Archive" ], special_use: { "Sent" => :Sent, "Archive" => :Archive })
    archived.deliver("Archive", header: mail_header(message_id: "<filed@acme>", date: Time.utc(2026, 11, 1, 9).rfc2822))
    sync(fastmail, archived)

    expect(fastmail.reload).to have_attributes(backfilled_at: nil, backfill_from: be_present,
                                               first_backfilled_at: be_present, mailboxes: %w[INBOX Sent Archive])
    expect(fastmail.backfilled_email?(Email.find_by!(message_id: "<filed@acme>"))).to be(true)
  end

  it "stores a message seen in two mailboxes once" do
    deliver("INBOX", "<self@fm>", from: "owner@fastmail.example")
    deliver("Sent", "<self@fm>", from: "owner@fastmail.example")

    expect(sync(fastmail).created).to eq(1)
  end

  it "keeps going past broken headers" do
    imap.deliver("INBOX", header: "From: not an address\r\nDate: someday\r\nSubject: =?bad?Q?x?=\r\n\r\n")

    sync(fastmail)

    expect(fastmail.reload).to be_connected
    expect(Email.sole).to have_attributes(from_address: "unknown@sender.invalid", from_name: "not an address", sent_at: Time.utc(2026, 12, 1, 10))
  end

  it "marks the Inbox failing when the login is refused, and connected again once it works" do
    refusing = FakeImap.new(refuse_login: "[AUTHENTICATIONFAILED] Invalid credentials")
    through_session = ->(server) { ->(inbox, &block) { Imap::Session.open(inbox, client: ->(*) { server }, &block) } }

    result = InboxSync.call(gmail, connect: through_session.(refusing), today:)

    expect(result).not_to be_ok
    expect(gmail.reload).to have_attributes(status: "failing", last_error: include("Invalid credentials"))
    expect(Inbox.pollable).not_to include(gmail)
    InboxSync.call(gmail, connect: through_session.(imap), today:)
    expect(gmail.reload).to have_attributes(status: "connected", last_error: nil)
  end

  it "only records a network error, so the next poll tries again" do
    unreachable = ->(_inbox, &_block) { raise Errno::ECONNREFUSED }

    result = InboxSync.call(gmail, connect: unreachable, today:)

    expect(result).not_to be_ok
    expect(gmail.reload).to have_attributes(status: "not_set_up", last_error: include("Connection refused"))
    expect(Inbox.pollable).to include(gmail)
  end

  it "only ever sends read-only commands" do
    gmail_message("<one@acme>", id: 1)
    sync(gmail)
    EmailSources.fetch(Email.all, connect: ->(_inbox, &block) { block.call(imap) })

    expect(imap.commands.uniq).to all(satisfy { Imap::ReadOnlyMailbox::READ_ONLY_COMMANDS.include?(_1) })
  end
end
