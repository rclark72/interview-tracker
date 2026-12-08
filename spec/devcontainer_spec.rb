require "rails_helper"

# The Codespaces image installs Ruby from its tag rather than from .tool-versions.
RSpec.describe "The dev container" do
  it "uses the Ruby in .tool-versions" do
    wanted = Rails.root.join(".tool-versions").read[/^ruby\s+(\S+)/, 1]

    expect(Rails.root.join(".devcontainer/Dockerfile").read).to match(/^FROM ruby:#{Regexp.escape(wanted)}-/)
  end
end
