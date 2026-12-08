require "rails_helper"

RSpec.describe Replay::PrefilterOnly do
  around do |example|
    Dir.mktmpdir do |dir|
      FileUtils.cp_r("#{file_fixture('replay')}/.", dir)
      @dir = dir
      example.run
    end
  end

  def run
    out = StringIO.new
    status = described_class.new(Replay::Samples.new(@dir, owner_addresses: [ "Owner@Home.example" ]), out:).run
    [ status, out.string ]
  end

  def row(report, file)
    report.split("## Every Email").last.lines.find { _1.start_with?("| ") && _1.include?(file) }
  end

  def append_label(file, eml, label:, thread:)
    File.binwrite(File.join(@dir, file), eml.gsub("\n", "\r\n"))
    File.open(File.join(@dir, "labels.csv"), "a") { _1.puts("#{file},gmail,#{label},,,,,#{thread},") }
  end

  it "decides every sample in date order, treating earlier interview Emails' senders and threads as known" do
    status, report = run

    expect(status).to eq(0)
    expect(row(report, "gmail/g-1.eml")).to include("interview", "pass", "keyword")
    expect(row(report, "gmail/g-2.eml")).to include("interview", "pass", "linked_thread")
    expect(row(report, "gmail/g-3.eml")).to include("interview", "pass", "known_contact")
    expect(report.index("gmail/g-1.eml")).to be < report.index("gmail/g-2.eml")
  end

  it "reports Lookalikes stopped and passed, with the deciding rule" do
    _, report = run

    expect(report).to include("Interview Emails: 3 passed, 0 stopped", "Lookalikes: 2 stopped, 1 passed")
    expect(row(report, "gmail/g-4.eml")).to include("lookalike", "stop", "noise_list")
    expect(row(report, "gmail/g-5.eml")).to include("lookalike", "stop", "no_match")
    expect(report[/## Passed Lookalikes.*?\n## /m]).to include("gmail/g-6.eml", "keyword")
  end

  it "leaves the owner's own messages out of the rules, as the app does" do
    _, report = run

    expect(report).to include("Sent by the owner, not prefiltered: 1")
    expect(row(report, "gmail/g-7.eml")).to include("sent")
  end

  it "does not let a Lookalike's sender or thread become known" do
    append_label("gmail/g-8.eml", <<~EML, label: "interview", thread: "t5")
      From: Digest <digest@news.example>
      Subject: Hello again
      Date: Sun, 8 Nov 2026 09:00:00 +0000
      Message-ID: <eight@news.example>

      Nothing to see.
    EML

    status, report = run

    expect(status).to eq(1)
    expect(row(report, "gmail/g-8.eml")).to include("interview", "stop", "no_match")
  end

  it "lists stopped interview Emails first and fails when there are any" do
    append_label("gmail/g-9.eml", <<~EML, label: "interview", thread: "t9")
      From: Alex <alex@quiet.example>
      Subject: Coffee?
      Date: Sun, 1 Nov 2026 09:00:00 +0000
      Message-ID: <nine@quiet.example>

      Fancy a chat about the team?
    EML

    status, report = run

    expect(status).to eq(1)
    expect(report).to include("Interview Emails: 3 passed, 1 stopped")
    stopped = report[/## Stopped interview Emails.*?\n## /m]
    expect(stopped).to include("gmail/g-9.eml", "no_match", "alex@quiet.example")
    expect(report.index("## Stopped interview Emails")).to be < report.index("## Passed Lookalikes")
  end

  it "makes no LLM call" do
    expect(LlmClient).not_to receive(:new)

    run
  end
end

RSpec.describe Replay::Samples do
  it "refuses a samples folder inside a git repository" do
    expect { described_class.dir("SAMPLES_DIR" => Rails.root.join("tmp/samples").to_s) }
      .to raise_error(SampleFetcher::Error, /inside the git repository/)
  end

  it "uses a samples folder outside any git repository" do
    Dir.mktmpdir do |dir|
      expect(described_class.dir("SAMPLES_DIR" => dir)).to eq(File.realpath(dir)).or eq(dir)
    end
  end

  it "says so when the folder has no labels.csv" do
    Dir.mktmpdir do |dir|
      expect { described_class.new(dir, owner_addresses: []).to_a }.to raise_error(Replay::Error, /labels\.csv/)
    end
  end
end
