require "rails_helper"

RSpec.describe "Hand Stage changes", type: :request do
  it "moves the Opportunity by hand and returns Home" do
    opportunity = Opportunity.start!(stage: "applied", company: Company.create!(name: "Quarry Labs"))

    patch opportunity_stage_path(opportunity), params: { stage: "offer" }

    expect(response).to redirect_to(root_path)
    expect(flash[:notice]).to eq("Quarry Labs moved to Offer.")
    expect(opportunity.reload.stage_changes.last).to have_attributes(to_stage: "offer", cause: "by_hand")
  end

  it "refuses a Stage that doesn't exist" do
    opportunity = Opportunity.start!(stage: "applied")

    patch opportunity_stage_path(opportunity), params: { stage: "hired" }

    expect(flash[:alert]).to eq("hired is not a Stage")
    expect(opportunity.reload.stage).to eq("applied")
  end
end
