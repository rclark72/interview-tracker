require "rails_helper"

RSpec.describe StageBoard do
  it "has a column per open Stage, then Closed holding the final Stages and Ghosted" do
    applied = Opportunity.start!(stage: "applied")
    rejected = Opportunity.start!(stage: "rejected")
    withdrawn = Opportunity.start!(stage: "withdrawn")
    Opportunity.start!(stage: "applied", merged_into: applied)

    columns = described_class.new.columns

    expect(columns.map(&:stage)).to eq(Stage::OPEN + [ "closed" ])
    expect(columns.find { _1.stage == "applied" }.opportunities).to eq([ applied ])
    expect(columns.last.opportunities).to contain_exactly(rejected, withdrawn)
  end
end
