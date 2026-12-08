require "rails_helper"

RSpec.describe EmailSources do
  let(:imap) { FakeImap.new }
  let(:inbox) { Inbox.create!(provider: :fastmail, address: "owner@fastmail.example") }
  let(:connect) { ->(_inbox, &block) { block.call(imap) } }

  before do
    imap.deliver("INBOX", header: mail_header(message_id: "<a@acme>"), raw: "Message-ID: <a@acme>\r\n\r\nHi Céline")
    imap.deliver("INBOX", header: mail_header(message_id: "<b@acme>"))
    InboxSync.call(inbox, connect:, today: Date.new(2026, 12, 8))
    imap.calls.clear
  end

  it "fetches the source of the Emails asked for, read-only, and keeps it" do
    wanted = Email.find_by!(message_id: "<a@acme>")

    expect(EmailSources.fetch([ wanted ], connect:)).to eq([ wanted ])
    expect(wanted.reload.raw_source).to eq("Message-ID: <a@acme>\r\n\r\nHi Céline")
    expect(Email.find_by!(message_id: "<b@acme>").raw_source).to be_nil
    expect(imap.calls.select { _1.first == :uid_fetch }.last.last).to include("BODY.PEEK[]")
  end

  it "finds the message by Message-ID after a UIDVALIDITY change" do
    imap.renumber("INBOX")
    wanted = Email.find_by!(message_id: "<b@acme>")

    EmailSources.fetch([ wanted ], connect:)

    expect(wanted.reload).to have_attributes(raw_source: include("Body of"), uidvalidity: 2, uid: 1001)
  end

  it "skips Emails whose source is already stored" do
    Email.update_all(raw_source: "kept")

    expect(EmailSources.fetch(Email.all, connect:)).to eq([])
    expect(imap.calls).to be_empty
  end
end
