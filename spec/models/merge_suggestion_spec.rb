require "rails_helper"

RSpec.describe MergeSuggestion do
  let!(:first) { Opportunity.start! }
  let!(:second) { Opportunity.start! }

  it "keeps each pair once, lower id first, in either order" do
    suggestion = described_class.suggest!(second, first, reason: :similar_role)

    expect(suggestion).to have_attributes(opportunity: first, other_opportunity: second, state: "open",
                                         reason: "Same Company, similar Role titles")
    expect(described_class.suggest!(first, second, reason: :revealed_company)).to be_nil
    expect(described_class.involving(second)).to eq([ suggestion ])
  end

  it "never pairs an Opportunity with itself" do
    expect(described_class.suggest!(first, first, reason: :similar_role)).to be_nil
    expect(described_class.new(opportunity: first, other_opportunity: first, reason: "Similar")).not_to be_valid
  end

  it "goes when either Opportunity is deleted" do
    described_class.suggest!(first, second, reason: :similar_role)

    expect { second.destroy! }.to change(described_class, :count).by(-1)
  end
end
