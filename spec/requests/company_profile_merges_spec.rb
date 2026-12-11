require "rails_helper"

# A Company merge made because the Company profiles match (AutomaticCompanyMerge) is answered from
# the Review list, like every Automatic merge.
RSpec.describe "Company profile merges", type: :request do
  let(:northwind) { Company.create!(name: "Northwind") }
  let(:freight) { Company.create!(name: "Northwind Freight") }
  let!(:staff) { Opportunity.start!(stage: "screening", company: northwind, role_title: "Staff Engineer") }
  let!(:staff_again) { Opportunity.start!(stage: "applied", company: freight, role_title: "Staff Engineer") }

  before do
    [ northwind, freight ].each { CompanyProfile.of(_1).update!(status: :found, website: "https://northwind.com") }
    AutomaticCompanyMerge.merge_if_sure!(freight)
  end

  it "shows the Company merge's Flag on the Review list, and the Opportunity merge it caused" do
    get root_path(review: "open")

    expect(response.body).to include("Northwind Freight merged into Northwind, which was the same Company")
    expect(response.body).to include("Merged with Northwind · Staff Engineer, which was the same Opportunity")
    expect(response.body.scan("merged automatically").size).to eq(2)
  end

  it "undoes the Opportunity merge along with the Company merge from its Flag" do
    company_flag = Flag.find_by!(record: Merge.find_by!(kept_type: "Company"))

    patch flag_path(company_flag), params: { decision: "undo" }

    expect(response).to redirect_to(root_path)
    expect(staff_again.reload).to have_attributes(company: freight, merged_into: nil)
    expect(Flag.open.count).to eq(0)
  end
end
