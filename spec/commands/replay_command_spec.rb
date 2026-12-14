require "rails_helper"
require "open3"

RSpec.describe "bin/rails replay" do
  def replay(samples_dir, *args)
    env = { "SAMPLES_DIR" => samples_dir, "RAILS_ENV" => "test", "GMAIL_ADDRESS" => "owner@home.example" }
    Open3.capture2e(env, Rails.root.join("bin/rails").to_s, "replay", *args, chdir: Rails.root.to_s)
  end

  around do |example|
    Dir.mktmpdir do |dir|
      FileUtils.cp_r("#{file_fixture('replay')}/.", dir)
      @dir = dir
      example.run
    end
  end

  describe "--prefilter-only" do
    it "reports on the samples folder and exits zero when every interview Email passes" do
      output, status = replay(@dir, "--prefilter-only")

      expect(status.exitstatus).to eq(0), output
      expect(output).to include("# Prefilter-only replay", "Interview Emails: 3 passed, 0 stopped")
    end

    it "refuses a samples folder inside a git repository" do
      output, status = replay(Rails.root.join("spec/fixtures/files/replay").to_s, "--prefilter-only")

      expect(status.exitstatus).not_to eq(0)
      expect(output).to include("inside the git repository")
    end
  end

  # The fixture folder holds a saved run with an answer recorded for every Email the prefilter
  # passes, the committed synthetic ones included. The test database has no LLM key, so a call
  # fails and is counted. Without the first answer, g-3 is not from a known Contact and the
  # prefilter stops it, so three calls fail.
  describe "a full run" do
    it "reports from the recorded answers, saves the run, and makes no LLM call the second time" do
      first, status = replay(@dir, "--model", "claude-haiku-5-5")

      expect(status.exitstatus).to eq(0), first
      expect(first).to include("# Replay with claude-haiku-5-5", "LLM calls: 0 new, 4 reused, 0 failed",
                               "Interview Emails: 3 caught, 0 missed", "Lookalikes: 3 stopped, 0 passed",
                               "Company: 3 of 3 right", "Threads on one Opportunity: 2 of 2",
                               "## Changes since run 20261208-090000-claude-haiku-5-5")
      synthetic = first[/^# Synthetic Emails.*/m]
      expect(synthetic).to include("made-up Emails from replay/synthetic,",
                                   "LLM calls: 0 new, 11 reused, 0 failed", "Interview Emails: 10 caught, 0 missed",
                                   "Lookalikes: 1 stopped, 0 passed", "synthetic/offer.eml")

      second, status = replay(@dir, "--model", "claude-haiku-5-5")

      expect(status.exitstatus).to eq(0), second
      expect(second).to include("LLM calls: 0 new, 4 reused, 0 failed", "Interview Emails: 3 caught, 0 missed")
      expect(Dir[File.join(@dir, "replay-runs/*.json")].size).to eq(3)
      expect(Dir[File.join(@dir, "replay-runs/*.md")].size).to eq(3)
    end

    it "never writes the checkout's database" do
      _, status = replay(@dir, "--model", "claude-haiku-5-5")

      expect(status.exitstatus).to eq(0)
      expect([ Email.count, Opportunity.count, Inbox.count ]).to eq([ 0, 0, 0 ])
    end

    it "calls the LLM for every Email with --fresh" do
      output, status = replay(@dir, "--model", "claude-haiku-5-5", "--fresh")

      expect(status.exitstatus).to eq(0), output
      expect(output).to include("LLM calls: 0 new, 0 reused, 3 failed", "no Anthropic key is saved")
    end

    it "compares with a named run" do
      output, status = replay(@dir, "--model", "claude-haiku-5-5", "--since", "nope")

      expect(status.exitstatus).not_to eq(0)
      expect(output).to include("No saved run named nope")
    end

    it "refuses a model it does not know" do
      output, status = replay(@dir, "--model", "gpt-1")

      expect(status.exitstatus).not_to eq(0)
      expect(output).to include("gpt-1", "claude-haiku-5-5")
    end
  end

  describe "with Settings in the checkout's database" do
    self.use_transactional_tests = false

    after { Setting.delete_all }

    it "uses the model in use and its key" do
      Setting.create!(llm_model: "claude-haiku-5-5")

      output, status = replay(@dir, "--fresh")

      expect(status.exitstatus).to eq(0), output
      expect(output).to include("# Replay with claude-haiku-5-5", "LLM calls: 0 new, 0 reused, 3 failed", "no Anthropic key is saved")
    end
  end
end
