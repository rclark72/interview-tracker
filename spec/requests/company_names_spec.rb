require "rails_helper"

RSpec.describe "Naming a Company by hand", type: :request do
  it "names the unknown Company of an Opportunity with a new Company" do
    opportunity = Opportunity.start!(stage: "applied", agency: Agency.create!(name: "Talentfront"))

    patch opportunity_company_path(opportunity), params: { value: "  Quarry   Labs " }

    expect(response).to redirect_to(opportunity_path(opportunity))
    expect(flash[:notice]).to eq("Company set to Quarry Labs.")
    expect(opportunity.reload.company.name).to eq("Quarry Labs")
    expect(opportunity.display_name).to eq("Quarry Labs")
  end

  it "uses the Company already called that, case, punctuation and legal suffix aside" do
    quarry = Company.create!(name: "Quarry Labs")
    opportunity = Opportunity.start!(stage: "applied")

    expect { patch opportunity_company_path(opportunity), params: { value: "quarry labs, inc." } }
      .not_to change(Company, :count)
    expect(opportunity.reload.company).to eq(quarry)
  end

  it "refuses a blank name" do
    opportunity = Opportunity.start!(stage: "applied")

    patch opportunity_company_path(opportunity), params: { value: " " }

    expect(flash[:alert]).to eq("Give the Company a name.")
    expect(opportunity.reload.company).to be_nil
  end

  it "renames a known Company" do
    company = Company.create!(name: "Quarry Lbas")
    opportunity = Opportunity.start!(stage: "applied", company:)

    patch company_path(company), params: { value: "Quarry Labs" }, headers: { "HTTP_REFERER" => opportunity_url(opportunity) }

    expect(response).to redirect_to(opportunity_url(opportunity))
    expect(flash[:notice]).to eq("Company renamed to Quarry Labs.")
    expect(company.reload.name).to eq("Quarry Labs")
  end

  it "renames a Company to its own name with a legal suffix" do
    company = Company.create!(name: "Quarry Labs")

    patch company_path(company), params: { value: "Quarry Labs, LLC" }

    expect(company.reload.name).to eq("Quarry Labs, LLC")
  end

  it "refuses a rename to another Company's name and points at merging" do
    Company.create!(name: "Quarry Labs")
    company = Company.create!(name: "Quarry")

    patch company_path(company), params: { value: "QUARRY LABS Ltd" }

    expect(flash[:alert]).to eq("Name is taken by another Company: merge with it instead")
    expect(company.reload.name).to eq("Quarry")
  end
end
