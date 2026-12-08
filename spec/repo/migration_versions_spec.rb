require "spec_helper"
require "pathname"
require "time"

# Threads build in parallel, so two branches that each pick "the next number" by hand collide on
# merge. `bin/rails generate migration` stamps the time it ran, which two branches never share.
ROOT = Pathname(__dir__).join("../..").expand_path unless defined?(ROOT)

RSpec.describe "Migration versions" do
  # Numbered by hand before this check. Leave them as they are: renumbering a run migration breaks
  # every database that ran it.
  LAST_HAND_NUMBERED = 20261208000071

  it "are timestamps from bin/rails generate migration" do
    versions = ROOT.glob("db/migrate/*.rb").map { |path| path.basename.to_s[/\A\d+/] }
    hand_numbered = versions.select do |version|
      next false if version.to_i <= LAST_HAND_NUMBERED

      time = Time.strptime(version, "%Y%m%d%H%M%S") rescue nil
      time.nil? || version.end_with?("000000") || version[8, 4] == "0000"
    end

    expect(hand_numbered).to be_empty,
      "Make these with `bin/rails generate migration` so they get a real timestamp: #{hand_numbered.join(", ")}"
  end
end
