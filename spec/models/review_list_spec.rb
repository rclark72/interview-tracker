require "rails_helper"

RSpec.describe ReviewList do
  let(:email) { Email.create!(email_attributes) }
  let(:applied) { Opportunity.start!(stage: "applied", role_title: "Staff Engineer") }
  let(:screening) { Opportunity.start!(stage: "screening") }
  let(:quiet) { Opportunity.start!(stage: "screening") }

  it "counts the open items and knows which Opportunities they are about" do
    Flag.create!(record: applied, email:, reason: :low_confidence, change_kind: :matched)
    Flag.create!(record: quiet, email:, reason: :low_confidence, change_kind: :matched, state: :confirmed)
    applied.suggested_changes.create!(field_name: "role_title", proposed_value: "Principal Engineer", email:)
    MergeSuggestion.create!(opportunity: applied, other_opportunity: screening, reason: "Same Company, similar titles")
    MergeSuggestion.create!(opportunity: applied, other_opportunity: quiet, reason: "Similar", state: :not_same)

    list = described_class.new

    expect(list.count).to eq(3)
    expect(list.open_items?(applied)).to be(true)
    expect(list.open_items?(screening)).to be(true)
    expect(list.open_items?(quiet)).to be(false)
    expect(list.for(applied).count).to eq(3)
    expect(list.for(screening).count).to eq(1)
  end

  it "is empty when nothing is open" do
    expect(described_class.new).to be_empty
  end
end
