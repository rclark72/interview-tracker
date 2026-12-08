require "rails_helper"

RSpec.describe EnvFlag do
  def enabled?(value)
    described_class.enabled?("SYNC_SCHEDULE", default: true, env: { "SYNC_SCHEDULE" => value })
  end

  it "uses the default when unset or blank" do
    expect(described_class.enabled?("SYNC_SCHEDULE", default: true, env: {})).to be(true)
    expect(described_class.enabled?("SYNC_SCHEDULE", default: false, env: {})).to be(false)
    expect(enabled?(" ")).to be(true)
  end

  it "reads common off values" do
    %w[0 false FALSE off no].each { |value| expect(enabled?(value)).to be(false) }
  end

  it "reads anything else as on" do
    %w[1 true on yes].each { |value| expect(enabled?(value)).to be(true) }
  end
end
