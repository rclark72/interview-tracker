require "rails_helper"

RSpec.describe CompanyProfile do
  include ActiveJob::TestHelper

  def company_with_domain(name, domain)
    Company.new(name:).tap { _1.add_domain(domain) }.tap(&:save!)
  end

  def lookups
    enqueued_jobs.select { _1["job_class"] == "LookUpCompanyProfileJob" }
  end

  # Lookups run once an LLM key is saved.
  before { Setting.current.update!(anthropic_api_key: "sk-ant-spec") }

  it "is looked up when a Company is made" do
    company = Company.create!(name: "Northwind Freight")

    expect(company.profile).to be_looking_up
    expect(lookups.size).to eq(1)
  end

  it "is skipped, with no lookup and no Flag, while the key in use is known not to search" do
    Setting.current.update!(llm_model: "gemini-3.5-flash-lite", gemini_api_key: "gem-spec")
    LlmKey.new(Setting.current, "gemini").cant_search!

    company = Company.create!(name: "Northwind Freight")

    expect(company.profile).to be_skipped
    expect(company.profile.failure_reason).to eq("Company profile needs billing on your Gemini key.")
    expect(lookups).to be_empty
    expect(company.flags).to be_empty
  end

  it "is not looked up when a Company is made before an LLM key is saved" do
    Setting.current.update!(anthropic_api_key: nil)
    company = Company.create!(name: "Northwind Freight")

    expect(company.profile).to be_nil
    expect(lookups).to be_empty
  end

  it "is looked up again when a Company known only by name is renamed, not when it has a domain" do
    by_name = Company.create!(name: "Northwind")
    with_domain = company_with_domain("Quarry", "quarry.example")
    clear_enqueued_jobs

    by_name.rename_by_hand!("Northwind Freight")
    with_domain.rename_by_hand!("Quarry Labs")
    by_name.rename_by_hand!("Northwind Freight")

    expect(lookups.map { _1["arguments"].first["_aj_globalid"] }).to eq([ by_name.to_global_id.to_s ])
  end

  it "is not looked up again for a renamed Company before an LLM key is saved, and the owner's Look up again says why" do
    Setting.current.update!(anthropic_api_key: nil)
    company = Company.create!(name: "Northwind")

    company.rename_by_hand!("Northwind Freight")
    expect(company.reload.profile).to be_nil

    expect(company.look_up_profile_later(by_owner: true)).to be_failed
    expect(lookups).to be_empty
  end

  it "is looked up again for the Company kept by a hand merge" do
    kept = company_with_domain("Northwind", "northwind.com")
    other = company_with_domain("Northwind Freight", "northwindfreight.com")
    clear_enqueued_jobs

    HandMerge.new(kept, other).merge!

    expect(lookups.size).to eq(1)
    expect(kept.profile.reload).to be_looking_up
  end

  it "looks up every Company without one, once" do
    Company.insert_all!([ { name: "Old One", name_key: "old one", created_at: Time.current, updated_at: Time.current } ])
    Company.create!(name: "New One")
    clear_enqueued_jobs

    described_class.look_up_missing_later
    described_class.look_up_missing_later

    expect(lookups.size).to eq(1)
  end

  it "clears its facts and its open Flag when it is the wrong company" do
    company = Company.create!(name: "Northwind")
    company.profile.update!(status: :found, summary: "A namesake", website: "https://northwind.io", sources: [ "https://x.example" ])
    company.flags.create!(change_kind: :profile, reason: :profile_by_name, after_value: "https://northwind.io")

    company.profile.wrong_company!(given_website: " northwind.com ")

    expect(company.profile.reload).to have_attributes(summary: nil, website: nil, sources: [], given_website: "northwind.com")
    expect(company.flags.reload).to be_empty
  end

  it "shows the logo for its website, else the Company's email domain" do
    company = company_with_domain("Northwind", "mail.northwind.com")

    expect(company.profile.logo_domain).to eq("mail.northwind.com")
    company.profile.update!(website: "https://www.northwind.com/about")
    expect(company.profile.logo_domain).to eq("northwind.com")
  end

  it "is undone from its Flag" do
    company = Company.create!(name: "Northwind")
    company.profile.update!(status: :found, summary: "A namesake")
    flag = company.flags.create!(change_kind: :profile, reason: :profile_by_name, after_value: "https://northwind.io")

    expect(flag.opportunity).to be_nil
    flag.undo!

    expect(company.profile.reload).to have_attributes(summary: nil, status: "not_found")
  end
end
