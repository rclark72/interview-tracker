require "rails_helper"
require "open3"

RSpec.describe "bin/rails replay --prefilter-only" do
  def replay(samples_dir, *args)
    env = { "SAMPLES_DIR" => samples_dir, "RAILS_ENV" => "test", "GMAIL_ADDRESS" => "owner@home.example" }
    Open3.capture2e(env, Rails.root.join("bin/rails").to_s, "replay", *args, chdir: Rails.root.to_s)
  end

  it "reports on the samples folder and exits zero when every interview Email passes" do
    Dir.mktmpdir do |dir|
      FileUtils.cp_r("#{file_fixture('replay')}/.", dir)

      output, status = replay(dir, "--prefilter-only")

      expect(status.exitstatus).to eq(0), output
      expect(output).to include("# Prefilter-only replay", "Interview Emails: 3 passed, 0 stopped")
    end
  end

  it "refuses a samples folder inside a git repository" do
    output, status = replay(Rails.root.join("spec/fixtures/files/replay").to_s, "--prefilter-only")

    expect(status.exitstatus).not_to eq(0)
    expect(output).to include("inside the git repository")
  end

  it "says only --prefilter-only exists so far" do
    output, status = replay(Dir.tmpdir)

    expect(status.exitstatus).not_to eq(0)
    expect(output).to include("--prefilter-only")
  end
end
