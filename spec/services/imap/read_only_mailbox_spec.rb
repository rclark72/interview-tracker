require "rails_helper"

RSpec.describe Imap::ReadOnlyMailbox do
  let(:imap) { FakeImap.new }

  before { imap.deliver("INBOX", header: mail_header(message_id: "<a@acme>"), attrs: { "X-GM-MSGID" => 42 }) }

  it "opens with EXAMINE and reads UIDVALIDITY and UIDNEXT" do
    box = described_class.new(imap).open("INBOX")

    expect(imap.calls.first).to eq([ :examine, "INBOX" ])
    expect([ box.uidvalidity, box.uidnext ]).to eq([ 1, 2 ])
  end

  it "fetches headers and bodies with BODY.PEEK only, so nothing is marked read" do
    box = described_class.new(imap, extra_attrs: [ "X-GM-MSGID" ]).open("INBOX")
    headers = []
    box.each_header([ 1 ]) { headers << _1 }

    expect(headers.sole).to include(uid: 1, attrs: { "X-GM-MSGID" => "42" })
    expect(headers.sole[:header]).to include("Message-ID: <a@acme>")
    expect(box.raw(1)).to include("Body of 1")
    fetched = imap.calls.select { _1.first == :uid_fetch }.flat_map(&:last).grep(/\ABODY/)
    expect(fetched).to all(start_with("BODY.PEEK["))
  end

  it "refuses any command that is not read-only" do
    box = described_class.new(imap)

    %i[select store uid_store copy uid_move append expunge delete].each do |command|
      expect { box.send(:command, command, "INBOX") }.to raise_error(described_class::WriteAttempt)
    end
    expect(imap.calls).to be_empty
  end

  it "carries on without a provider attribute the server rejects" do
    server = FakeImap.new(unknown_attrs: [ "THREADID" ])
    server.deliver("INBOX", header: mail_header(message_id: "<b@acme>"))
    headers = []
    described_class.new(server, extra_attrs: [ "THREADID" ]).open("INBOX").each_header([ 1 ]) { headers << _1 }

    expect(headers.sole).to include(uid: 1, attrs: {})
  end

  it "finds only UIDs above the cursor, though IMAP's n:* always matches the newest message" do
    box = described_class.new(imap).open("INBOX")

    expect(box.uids_after(1)).to eq([])
    expect(box.uids_after(0)).to eq([ 1 ])
  end

  it "is the only code that sends commands on an IMAP connection" do
    sources = Rails.root.glob("{app,lib}/**/*.rb").to_h { [ _1.relative_path_from(Rails.root).to_s, _1.read ] }
    calls = sources.transform_values { _1.scan(/(?<![\w."])@?imap&?\.(\w+\??)/).flatten.uniq }.reject { _2.empty? }

    expect(calls.values.flatten.uniq - %w[login starttls logout disconnect disconnected? public_send]).to be_empty
    expect(calls.select { _2.include?("public_send") }.keys).to eq([ "app/services/imap/read_only_mailbox.rb" ])
    expect(described_class::READ_ONLY_COMMANDS).to contain_exactly(:clear_responses, :examine, :list, :responses, :uid_search, :uid_fetch)
  end
end
