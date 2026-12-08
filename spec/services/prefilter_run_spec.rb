require "rails_helper"

# Prefilter.call: the batch run over stored Emails, reading only what the rules need from the server.
RSpec.describe Prefilter, ".call" do
  let(:imap) { FakeImap.new }
  let(:inbox) { Inbox.create!(provider: :fastmail, address: "owner@fastmail.example") }
  let(:connect) { ->(_inbox, &block) { block.call(imap) } }

  def deliver(message_id, mailbox: "INBOX", raw_body: "Hello", **header)
    head = mail_header(message_id:, **header)
    imap.deliver(mailbox, header: head, raw: head + raw_body)
  end

  def sync_and_prefilter
    InboxSync.call(inbox, connect:, today: Date.new(2026, 12, 8))
    imap.calls.clear
    Prefilter.call(Email.all, connect:)
  end

  def fetched_attrs = imap.calls.select { _1.first == :uid_fetch }.flat_map(&:last)

  it "keeps a stopped Email as a Filtered email, headers only, with the rule that stopped it" do
    deliver("<sale@shop>", from: "news@shop.example", subject: "Winter sale", raw_body: "50% off")

    sync_and_prefilter

    expect(Email.sole).to have_attributes(processing_state: "filtered", prefilter_rule: "no_match", raw_source: nil,
                                          from_address: "news@shop.example", subject: "Winter sale")
  end

  it "keeps the body of an Email that passed on a body keyword, waiting unprocessed for the LLM" do
    deliver("<hi@acme>", from: "jo@acme.example", subject: "Quick question", raw_body: "Free for an interview?")

    sync_and_prefilter

    expect(Email.sole).to have_attributes(processing_state: "unprocessed", prefilter_rule: "keyword",
                                          raw_source: include("Free for an interview?"))
  end

  it "never fetches the body of a noise-list sender, only its structure" do
    deliver("<alert@li>", from: "jobalerts-noreply@linkedin.com", subject: "New roles for you")

    sync_and_prefilter

    expect(Email.sole).to have_attributes(processing_state: "filtered", prefilter_rule: "noise_list")
    expect(fetched_attrs).to include("BODYSTRUCTURE")
    expect(fetched_attrs).not_to include("BODY.PEEK[]")
  end

  it "decides header-only rules without asking the server anything" do
    deliver("<ats@gh>", from: "no-reply@greenhouse.io", subject: "Thanks")

    sync_and_prefilter

    expect(Email.sole).to have_attributes(processing_state: "unprocessed", prefilter_rule: "ats_host")
    expect(imap.calls.map(&:first)).not_to include(:uid_fetch)
  end

  it "spots a calendar invite from the message structure, as a part or an .ics attachment" do
    invite = <<~MIME.gsub("\n", "\r\n")
      --b
      Content-Type: text/plain

      See you then
      --b
      Content-Type: text/calendar; method=REQUEST

      BEGIN:VCALENDAR
      END:VCALENDAR
      --b--
    MIME
    attached = invite.sub("Content-Type: text/calendar; method=REQUEST",
                          "Content-Type: application/octet-stream\r\nContent-Disposition: attachment; filename=\"chat.ics\"")
    multipart = { from: "pat@gmail.example", subject: "Catch up", content_type: 'multipart/mixed; boundary="b"' }
    deliver("<part@x>", raw_body: invite, **multipart)
    deliver("<ics@x>", raw_body: attached, **multipart)
    deliver("<plain@x>", from: "pat@gmail.example", subject: "Catch up", raw_body: "See you then")

    sync_and_prefilter

    expect(Email.find_by!(message_id: "<part@x>").prefilter_rule).to eq("calendar_invite")
    expect(Email.find_by!(message_id: "<ics@x>").prefilter_rule).to eq("calendar_invite")
    expect(Email.find_by!(message_id: "<plain@x>").prefilter_rule).to eq("no_match")
  end

  it "never puts sent mail through the rules" do
    deliver("<mine@x>", mailbox: "Sent", from: "owner@fastmail.example", subject: "Hello there")

    sync_and_prefilter

    expect(Email.sole).to have_attributes(direction: "sent", processing_state: "unprocessed", prefilter_rule: nil)
  end

  it "leaves Emails it has already decided alone" do
    deliver("<sale@shop>", from: "news@shop.example", subject: "Winter sale")
    sync_and_prefilter
    imap.calls.clear

    Prefilter.call(Email.all, connect:)

    expect(imap.calls).to be_empty
  end
end
