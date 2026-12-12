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

  it "merges a Company whose email domain is the website on another Company's profile, though its own profile isn't found" do
    northwind = company_with_profile("Northwind", website: "https://northwind.com")
    freight = Company.new(name: "Northwind Freight").tap { _1.add_domain("northwind.com") }.tap(&:save!)
    stub_anthropic(anthropic_body({ "found" => false }))

    look_up(freight)

    expect(Merge.sole).to have_attributes(kept: northwind, other: freight, automatic: true)
  end

  it "merges every Company its profile shows is the same one into the oldest" do
    northwind = company_with_profile("Northwind", website: "https://northwind.com")
    logistics = company_with_profile("Northwind Logistics", linkedin_url: "https://www.linkedin.com/company/northwind")
    freight = company_with_given_website("Northwind Freight", "northwind.com")

    look_up(freight)

    expect(Merge.order(:id).map { [ _1.kept, _1.other ] }).to eq([ [ northwind, freight ], [ northwind, logistics ] ])
    expect([ freight, logistics ].map { _1.reload.merged_into }).to eq([ northwind, northwind ])
  end

  it "merges on a LinkedIn page however its address is written" do
    northwind = company_with_profile("Northwind Logistics", website: "https://northwind.io",
                                                            linkedin_url: "https://uk.linkedin.com/company/northwind/about/?trk=x")
    freight = company_with_given_website("Northwind Freight", "northwind.com")

    look_up(freight)

    expect(Merge.sole).to have_attributes(kept: northwind, other: freight)
  end

  it "doesn't take a website on a subdomain of another Company's email domain as that Company's" do
    Company.new(name: "Google").tap { _1.add_domain("google.com") }.tap(&:save!)
    stub_anthropic(anthropic_body(answer.merge("website" => "https://area120.google.com", "linkedin_url" => nil)))
    area120 = company_with_given_website("Area 120", "area120.google.com")

    look_up(area120)

    expect(Merge.count).to eq(0)
  end

  it "doesn't take a Company emailing from a subdomain of another Company's website as that Company" do
    company_with_profile("Google", website: "https://google.com")
    area120 = Company.new(name: "Area 120").tap { _1.add_domain("area120.google.com") }.tap(&:save!)
    stub_anthropic(anthropic_body({ "found" => false }))

    look_up(area120)

    expect(Merge.count).to eq(0)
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

  it "keeps the profile it filled, and the owner's confirm, when the Merge can't be made" do
    company_with_profile("Northwind", website: "https://northwind.com")
    by_name = Company.create!(name: "Northwind Freight")
    allow(HandMerge).to receive(:between).and_raise(HandMerge::NotMergeable, "already merged")

    look_up(by_name)
    flag = Flag.open.sole
    flag.confirm!

    expect(by_name.profile.reload).to have_attributes(status: "found", website: "https://www.northwind.com")
    expect(flag.reload).to be_confirmed
    expect(Merge.count).to eq(0)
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

    it "still splits the Companies when an Opportunity merge it caused can't be undone, leaving that one and its Flag" do
      look_up(freight)
      opportunity_merge = Merge.find_by!(kept_type: "Opportunity")
      offer = Opportunity.start!(stage: "offer", company: northwind, role_title: "Principal Engineer")
      HandMerge.between(staff, offer).merge!

      Flag.open.find_by!(record: Merge.find_by!(kept_type: "Company")).undo!

      expect(freight.reload.merged_into).to be_nil
      expect(manager.reload.company).to eq(freight)
      expect(opportunity_merge.reload).to be_merged
      expect(Flag.open.sole.record).to eq(opportunity_merge)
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
