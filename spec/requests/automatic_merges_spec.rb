require "rails_helper"

RSpec.describe "Automatic merges", type: :request do
  let(:quarry) { Company.create!(name: "Quarry Labs") }
  let!(:kept) { Opportunity.start!(stage: "screening", company: quarry, role_title: "Staff Engineer") }
  let!(:other) { Opportunity.start!(stage: "applied", company: quarry, role_title: "Staff Engineer") }

  before { AutomaticMerge.merge_if_sure!(kept, other, revealed: false) }

  it "shows its Flag on the kept Opportunity's page" do
    get opportunity_path(kept)

    expect(response.body).to include("Merged with Quarry Labs · Staff Engineer, which was the same Opportunity")
    expect(response.body).to include("merged automatically")
  end

  it "splits the two apart when its Flag is undone" do
    patch flag_path(Flag.sole), params: { decision: "undo" }

    expect(response).to redirect_to(opportunity_path(kept))
    expect(other.reload.merged_into).to be_nil
    expect(Flag.sole).to be_undone
  end
end
