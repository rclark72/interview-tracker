require "rails_helper"

# A Company profile that shows another Company is the same one merges the two automatically, with a
# Flag (docs/adr/0004-every-merge-automatic-and-undoable.md, slice M5).
RSpec.describe CompanyProfileLookup, "merging Companies whose profiles match" do
  include ActiveJob::TestHelper

  let(:answer) do
    { "found" => true, "name" => "Northwind Freight", "website" => "https://www.northwind.com",
      "linkedin_url" => "https://www.linkedin.com/company/northwind", "summary" => "Freight software.",
      "sources" => [] }
  end

  before do
    llm_setting
    stub_anthropic(anthropic_body(answer))
  end

  def look_up(company)
    described_class.new(brand_colour: ->(_) { nil }).call(company)
  end

  def company_with_profile(name, **profile)
    Company.create!(name:).tap { CompanyProfile.of(_1).update!(status: :found, looked_up_by: :website, **profile) }
  end

  def company_with_given_website(name, website)
    Company.create!(name:).tap { CompanyProfile.of(_1).update!(status: :looking_up, given_website: website) }
  end

  it "merges a Company whose profile gives the same website as another's, keeping the older one, with a Flag" do
    northwind = company_with_profile("Northwind", website: "https://northwind.com/")
    freight = company_with_given_website("Northwind Freight", "northwind.com")

    look_up(freight)

    merge = Merge.sole
    expect(merge).to have_attributes(kept: northwind, other: freight, automatic: true, state: "merged")
    expect(freight.reload.merged_into).to eq(northwind)
    expect(Flag.open.sole).to have_attributes(record: merge, change_kind: "merged")
  end

  it "merges a Company whose profile gives the same LinkedIn page as another's" do
    northwind = company_with_profile("Northwind Logistics", website: "https://northwind.io",
                                                            linkedin_url: "https://linkedin.com/company/Northwind/")
    freight = company_with_given_website("Northwind Freight", "northwind.com")

    look_up(freight)

    expect(Merge.sole).to have_attributes(kept: northwind, other: freight, automatic: true)
  end

  it "merges a Company whose profile's website is on another Company's email domain" do
    northwind = Company.new(name: "Northwind").tap { _1.add_domain("northwind.com") }.tap(&:save!)
    freight = company_with_given_website("Northwind Freight", "https://www.northwind.com")

    look_up(freight)

    expect(Merge.sole).to have_attributes(kept: northwind, other: freight, automatic: true)
    expect(northwind.reload.domain_names).to eq([ "northwind.com" ])
  end

  it "leaves Companies whose profiles give another website and LinkedIn page apart" do
    company_with_profile("Northwind Labs", website: "https://northwind.dev", linkedin_url: "https://www.linkedin.com/company/northwind-labs")
    freight = company_with_given_website("Northwind Freight", "northwind.com")

    look_up(freight)

    expect(Merge.count).to eq(0)
  end

  it "doesn't merge on a profile Flagged as possibly the wrong company until the owner confirms it" do
    northwind = company_with_profile("Northwind", website: "https://northwind.com")
    by_name = Company.create!(name: "Northwind Freight")

    look_up(by_name)

    expect(Merge.count).to eq(0)
    flag = Flag.open.sole
    expect(flag).to have_attributes(record: by_name, change_kind: "profile")

    flag.confirm!

    expect(Merge.sole).to have_attributes(kept: northwind, other: by_name, automatic: true)
  end

  it "doesn't merge with another Company on its profile while that profile is Flagged as possibly the wrong company" do
    northwind = company_with_profile("Northwind", website: "https://northwind.com")
    northwind.flags.create!(change_kind: :profile, reason: :profile_by_name, after_value: "https://northwind.com")
    freight = company_with_given_website("Northwind Freight", "northwind.com")

    look_up(freight)

    expect(Merge.count).to eq(0)
  end

  it "never merges a pair whose Merge was undone" do
    northwind = company_with_profile("Northwind", website: "https://northwind.com/")
    freight = company_with_given_website("Northwind Freight", "northwind.com")
    look_up(freight)
    Merge.sole.undo!

    look_up(freight.reload)

    expect(Merge.sole).to be_undone
    expect(northwind.reload.merged_into).to be_nil
  end

  describe "the cascade" do
    let!(:northwind) { company_with_profile("Northwind", website: "https://northwind.com") }
    let!(:freight) { company_with_given_website("Northwind Freight", "northwind.com") }
    let!(:staff) { Opportunity.start!(stage: "screening", company: northwind, role_title: "Staff Engineer") }
    let!(:staff_again) { Opportunity.start!(stage: "applied", company: freight, role_title: "Staff Engineer") }
    let!(:manager) { Opportunity.start!(stage: "applied", company: freight, role_title: "Engineering Manager") }

    it "merges the Opportunities the Company merge leaves surely the same, each with its own Flag" do
      look_up(freight)

      company_merge = Merge.find_by!(kept_type: "Company")
      opportunity_merge = Merge.find_by!(kept_type: "Opportunity")
      expect(opportunity_merge).to have_attributes(kept: staff, other: staff_again, automatic: true, caused_by: company_merge)
      expect(Flag.open.map(&:record)).to contain_exactly(company_merge, opportunity_merge)
      expect(manager.reload).to have_attributes(company: northwind, merged_into: nil)
    end

    it "undoes the Opportunity merges first when the Company merge is undone, leaving them free to merge again" do
      look_up(freight)
      company_flag = Flag.open.find_by!(record: Merge.find_by!(kept_type: "Company"))

      company_flag.undo!

      expect(Merge.all.map(&:state)).to eq(%w[undone undone])
      expect(Flag.open.count).to eq(0)
      expect(freight.reload.merged_into).to be_nil
      expect(staff_again.reload).to have_attributes(company: freight, merged_into: nil)
      expect(manager.reload.company).to eq(freight)
      expect(staff.reload.company).to eq(northwind)
      expect(Merge.not_same?(staff, staff_again)).to be(false)
      expect(Merge.not_same?(northwind, freight)).to be(true)
    end

    it "keeps the Company merge when only the Opportunity merge it caused is undone" do
      look_up(freight)

      Flag.open.find_by!(record: Merge.find_by!(kept_type: "Opportunity")).undo!

      expect(freight.reload.merged_into).to eq(northwind)
      expect(staff_again.reload).to have_attributes(company: northwind, merged_into: nil)
      expect(Merge.not_same?(staff, staff_again)).to be(true)
    end
  end
end
