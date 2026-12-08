require "rails_helper"

RSpec.describe "Test environment" do
  it "uses fixed test-only encryption keys" do
    encryption = Rails.application.config.active_record.encryption
    expect(encryption.primary_key).to start_with("test-only-")
    expect(encryption.deterministic_key).to start_with("test-only-")
    expect(encryption.key_derivation_salt).to start_with("test-only-")
  end

  it "blocks network access" do
    expect { Net::HTTP.get(URI("https://example.com/")) }.to raise_error(WebMock::NetConnectNotAllowedError)
  end

  it "queues Sidekiq jobs in memory" do
    expect(Sidekiq::Testing).to be_fake
  end

  it "keeps the scheduled sync off" do
    expect(Rails.configuration.x.sync_schedule).to be(false)
  end
end
