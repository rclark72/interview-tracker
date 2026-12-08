# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe SampleFetcher do
  let(:account) do
    SampleFetcher::Account.new(name: "gmail", prefix: "g", host: "h", user: "u", password: "p",
                               mailboxes: ["[Gmail]/All Mail"], thread_attr: "X-GM-THRID")
  end
  let(:imap) do
    FakeImap.new({ "[Gmail]/All Mail" => [
      { uid: 10, thread: 1, raw: "From: jo@acme.com\r\n\r\nhello",
        header: header(from: "Jo <jo@acme.com>", subject: "Staff Engineer role at Acme") },
      { uid: 11, thread: 2, raw: "x",
        header: header(from: "LinkedIn <jobalerts-noreply@linkedin.com>", subject: "New jobs for you") },
      { uid: 12, thread: 3, raw: "x", header: header(from: "Shop <deals@shop.com>", subject: "Order shipped") }
    ] })
  end
  let(:connect) { ->(_account, &blk) { blk.call(imap) } }
  let(:out) { StringIO.new }

  around { |ex| Dir.mktmpdir { |d| @dir = d; ex.run } }

  def run_list(**kw) = described_class.list(accounts: [account], dir: @dir, connect:, out:, today: Date.new(2026, 12, 7), **kw)
  def run_fetch = described_class.fetch(accounts: [account], dir: @dir, connect:, out:)

  it "lists likely interview mail and lookalikes, skipping unrelated mail" do
    expect(run_list).to eq(2)
    rows = CSV.read(File.join(@dir, "candidates.csv"), headers: true)
    expect(rows.map { |r| r["uid"] }).to contain_exactly("10", "11")
    expect(rows.map { |r| r["guess"] }).to contain_exactly("outreach", "job_alert")
    expect(imap.calls).to include([:uid_search, ["SINCE", "08-Oct-2026"]])
  end

  it "won't overwrite candidates.csv without force" do
    run_list
    expect { run_list }.to raise_error(SampleFetcher::Error, /--force/)
    expect(run_list(force: true)).to eq(2)
  end

  it "downloads picked rows as .eml and pre-fills labels.csv once" do
    run_list
    path = File.join(@dir, "candidates.csv")
    rows = CSV.read(path, headers: true)
    rows.each { |r| r["pick"] = "y" if r["uid"] == "10" }
    File.write(path, rows.to_csv)

    expect(run_fetch).to eq(1)
    expect(File.read(File.join(@dir, "gmail/g-10.eml"))).to include("hello")
    labels = CSV.read(File.join(@dir, "labels.csv"), headers: true)
    expect(labels.first.to_h).to include("file" => "gmail/g-10.eml", "label" => "interview",
                                         "kind" => "outreach", "thread" => "1")
    expect(run_fetch).to eq(0)
    expect(CSV.read(File.join(@dir, "labels.csv"), headers: true).size).to eq(1)
  end

  it "refuses when UIDVALIDITY changed since list" do
    run_list
    path = File.join(@dir, "candidates.csv")
    rows = CSV.read(path, headers: true)
    rows.each { |r| r["pick"] = "y"; r["uidvalidity"] = "1" }
    File.write(path, rows.to_csv)
    expect { run_fetch }.to raise_error(SampleFetcher::Error, /UIDVALIDITY/)
  end

  it "refuses a samples folder inside a git repo" do
    Dir.mkdir(File.join(@dir, ".git"))
    expect { described_class.samples_dir("SAMPLES_DIR" => File.join(@dir, "s")) }
      .to raise_error(SampleFetcher::Error, /inside the git repository/)
  end

  it "reads accounts from env and skips incomplete ones" do
    accts = SampleFetcher::Accounts.from_env("FASTMAIL_ADDRESS" => "me@fm.com", "FASTMAIL_APP_PASSWORD" => "abcd efgh",
                                             "FASTMAIL_MAILBOXES" => "INBOX, Jobs", "GMAIL_ADDRESS" => "me@gmail.com")
    expect(accts.map(&:name)).to eq(["fastmail"])
    expect(accts.first.password).to eq("abcdefgh")
    expect(accts.first.mailboxes).to eq(%w[INBOX Jobs])
  end
end
