require "rails_helper"

RSpec.describe SyncSchedule do
  def checkout(linked:)
    Dir.mktmpdir.tap do |root|
      linked ? File.write(File.join(root, ".git"), "gitdir: /elsewhere\n") : Dir.mkdir(File.join(root, ".git"))
    end
  end

  it "polls on a schedule in the main checkout and never in a branch worktree" do
    expect(described_class.enabled?(root: checkout(linked: false), env: {})).to be(true)
    expect(described_class.enabled?(root: checkout(linked: true), env: {})).to be(false)
  end

  it "lets SYNC_SCHEDULE turn it on or off" do
    expect(described_class.enabled?(root: checkout(linked: false), env: { "SYNC_SCHEDULE" => "0" })).to be(false)
    expect(described_class.enabled?(root: checkout(linked: true), env: { "SYNC_SCHEDULE" => "1" })).to be(true)
  end

  it "starts nothing when off" do
    ticks = 0

    expect(described_class.start(enabled: false) { ticks += 1 }).to be_nil
    expect(ticks).to eq(0)
  end

  it "polls at once when started, then every interval" do
    ticks = Queue.new
    schedule = described_class.start(enabled: true, interval: 0.05) { ticks << :tick }

    3.times { Timeout.timeout(2) { ticks.pop } }
  ensure
    schedule&.shutdown
  end
end
