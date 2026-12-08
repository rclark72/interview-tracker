require "rails_helper"

RSpec.describe Email do
  def build(**attributes)
    Email.new(message_id: "<a@b>", from_address: "Jo@Acme.example", sent_at: Time.current,
              direction: :incoming, **attributes)
  end

  it "is unique by Message-ID and normalizes the sender" do
    build.save!

    expect(build).not_to be_valid
    expect(Email.first.from_domain).to eq("acme.example")
  end

  it "is a Lookalike when checked and not relevant" do
    expect(build(processing_state: :checked, relevant: false, relevance_reason: "job alert")).to be_lookalike
    expect(build(processing_state: :checked)).not_to be_valid
  end
end
