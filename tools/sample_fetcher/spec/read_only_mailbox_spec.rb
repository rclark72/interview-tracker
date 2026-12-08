# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe SampleFetcher::ReadOnlyMailbox do
  let(:imap) do
    FakeImap.new({ "INBOX" => [{ uid: 5, header: header(from: "a@b.com", subject: "Hi"), raw: "RAW", thread: 99 }] })
  end

  it "opens with EXAMINE and remembers UIDVALIDITY" do
    box = described_class.new(imap).open("INBOX")
    expect(imap.calls.first).to eq([:examine, "INBOX"])
    expect(box.uidvalidity).to eq(7)
  end

  it "searches by SINCE date in IMAP format" do
    box = described_class.new(imap).open("INBOX")
    box.uids_since(Date.new(2026, 10, 8))
    expect(imap.calls.last).to eq([:uid_search, ["SINCE", "08-Oct-2026"]])
  end

  it "fetches only with BODY.PEEK so nothing is marked read" do
    box = described_class.new(imap, thread_attr: "X-GM-THRID").open("INBOX")
    box.each_header([5]) { |_| nil }
    box.raw(5)
    fetched = imap.calls.select { |c| c.first == :uid_fetch }.flat_map(&:last)
    bodies = fetched.select { |a| a.start_with?("BODY") }
    expect(bodies).to all(start_with("BODY.PEEK"))
  end

  it "returns header, uid and thread" do
    box = described_class.new(imap, thread_attr: "X-GM-THRID").open("INBOX")
    got = []
    box.each_header([5]) { |m| got << m }
    expect(got.first).to include(uid: 5, thread: "99")
    expect(got.first[:header]).to include("Subject: Hi")
  end

  it "returns the raw message" do
    expect(described_class.new(imap).open("INBOX").raw(5)).to eq("RAW")
  end

  it "carries on without threads when the server rejects the thread attribute" do
    fm = FakeImap.new({ "INBOX" => [{ uid: 1, header: header(from: "x@y.z", subject: "s"), raw: "R" }] },
                      thread_key: "THREADID", reject_thread: true)
    got = []
    described_class.new(fm, thread_attr: "THREADID").open("INBOX").each_header([1]) { |m| got << m }
    expect(got.first).to include(uid: 1, thread: nil)
  end

  it "only ever calls read-only IMAP commands" do
    lib = Dir[File.expand_path("../lib/**/*.rb", __dir__)].map { |f| File.read(f) }.join
    called = lib.scan(/(?<!["\w.])@?imap&?\.(\w+)/).flatten.uniq
    expect(called - %w[examine responses uid_search uid_fetch login logout disconnect]).to be_empty
    expect(called).to include("examine", "uid_fetch")
  end
end
