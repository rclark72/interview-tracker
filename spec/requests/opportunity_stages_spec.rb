require "rails_helper"

RSpec.describe "Hand Stage changes", type: :request do
  let(:opportunity) { Opportunity.start!(stage: :applied, role_title: "Staff Engineer") }

  it "moves the Opportunity and returns to Home" do
    patch opportunity_stage_path(opportunity), params: { stage: "ghosted" }

    expect(response).to redirect_to(root_path)
    expect(response).to have_http_status(:see_other)
    expect(opportunity.reload.stage_changes.last).to have_attributes(to_stage: "ghosted", cause: "by_hand")
  end

  it "refuses a value that is not a Stage" do
    patch opportunity_stage_path(opportunity), params: { stage: "closed" }

    expect(response).to have_http_status(:unprocessable_content)
    expect(opportunity.reload.stage).to eq("applied")
  end

  it "does not move a merged Opportunity" do
    other = Opportunity.start!(stage: :applied)
    opportunity.update!(merged_into: other)

    patch opportunity_stage_path(opportunity), params: { stage: "screening" }

    expect(response).to have_http_status(:not_found)
  end
end
