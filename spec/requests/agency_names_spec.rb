require "rails_helper"

# The copy of a rename and of a rename that merges is checked once, for Companies
# (spec/requests/company_names_spec.rb); an Agency's goes the same way.
RSpec.describe "Renaming an Agency by hand", type: :request do
  let(:agency) { Agency.create!(name: "Talent Frnt") }
  let(:opportunity) { Opportunity.start!(stage: "applied", agency:) }

  it "renames the Agency" do
    patch agency_path(agency), params: { value: " Talent  Front " }, headers: { "HTTP_REFERER" => opportunity_url(opportunity) }

    expect(response).to redirect_to(opportunity_url(opportunity))
    expect(flash[:notice]).to be_present
    expect(agency.reload.name).to eq("Talent Front")
  end

  it "refuses a blank name" do
    patch agency_path(agency), params: { value: " " }

    expect(flash[:alert]).to be_present
    expect(agency.reload.name).to eq("Talent Frnt")
  end

  it "merges an Agency renamed to another Agency's name into that one, with a Flag that undoes it" do
    talentfront = Agency.create!(name: "Talentfront")

    patch agency_path(agency), params: { value: "talentfront, inc." }, headers: { "HTTP_REFERER" => opportunity_url(opportunity) }

    expect(response).to redirect_to(opportunity_url(opportunity))
    expect(opportunity.reload.agency).to eq(talentfront)
    expect(agency.reload.merged_into).to eq(talentfront)
    expect(Flag.sole).to have_attributes(record: Merge.sole, change_kind: "merged", state: "open")

    patch flag_path(Flag.sole), params: { decision: "undo" }

    expect(opportunity.reload.agency).to eq(agency)
    expect(agency.reload).to have_attributes(merged_into: nil, name: "Talent Frnt")
  end
end
