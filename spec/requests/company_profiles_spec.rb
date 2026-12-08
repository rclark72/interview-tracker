require "rails_helper"

RSpec.describe "The Company profile", type: :request do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Northwind") }
  let(:opportunity) { Opportunity.start!(stage: "applied", company:) }

  before { company.create_profile!(status: :found, summary: "A namesake", website: "https://northwind.io") }

  it "is looked up again on request" do
    llm_setting
    clear_enqueued_jobs

    post company_profile_path(company), headers: { "HTTP_REFERER" => opportunity_path(opportunity) }

    expect(response).to redirect_to(opportunity_path(opportunity))
    expect(LookUpCompanyProfileJob).to have_been_enqueued.with(company)
    expect(company.profile.reload).to be_looking_up
  end

  it "isn't looked up again while no LLM key is saved, and says to save one" do
    clear_enqueued_jobs

    post company_profile_path(company), headers: { "HTTP_REFERER" => opportunity_path(opportunity) }

    expect(LookUpCompanyProfileJob).not_to have_been_enqueued
    expect(company.profile.reload).to be_failed
    expect(flash[:notice]).to eq("No LLM key is saved yet (no Anthropic key is saved). Save one in Settings, then look it up again.")
  end

  it "isn't looked up again while the LLM key in use is failing, but waits for the key to be fixed" do
    LlmKey.new(llm_setting, "anthropic").failing!(:no_credits)
    clear_enqueued_jobs

    post company_profile_path(company), headers: { "HTTP_REFERER" => opportunity_path(opportunity) }

    expect(LookUpCompanyProfileJob).not_to have_been_enqueued
    expect(CompanyProfile.failed_because_of_key).to eq([ company.profile ])
    expect(company.profile.summary).to eq("A namesake")
  end

  it "is cleared and looked up from the right website when it is the wrong company" do
    llm_setting
    clear_enqueued_jobs

    patch company_profile_path(company), params: { website: "northwind.com" }

    expect(company.profile.reload).to have_attributes(summary: nil, given_website: "northwind.com", status: "looking_up")
    expect(LookUpCompanyProfileJob).to have_been_enqueued.with(company)
    expect(flash[:notice]).to eq("Looking up Northwind at northwind.com.")
  end

  it "is only cleared when no website is given" do
    clear_enqueued_jobs

    patch company_profile_path(company), params: { website: "" }

    expect(company.profile.reload).to have_attributes(summary: nil, status: "not_found")
    expect(LookUpCompanyProfileJob).not_to have_been_enqueued
  end

  it "refuses a website that isn't one" do
    patch company_profile_path(company), params: { website: "not a website" }

    expect(flash[:alert]).to include("Given website")
    expect(company.profile.reload.summary).to eq("A namesake")
  end

  it "shows the logo from Brandfetch for the profile's website once a client ID is saved" do
    get opportunity_path(opportunity)
    expect(response.body).not_to include("cdn.brandfetch.io")

    Setting.current.update!(brandfetch_client_id: "spec-client")
    get opportunity_path(opportunity)
    expect(response.body).to include(%(src="https://cdn.brandfetch.io/domain/northwind.io?c=spec-client"))
  end

  it "saves the Brandfetch client ID in Settings" do
    stub_request(:get, "https://cdn.brandfetch.io/domain/brandfetch.com?c=id-123")
      .to_return(status: 200, headers: { "Content-Type" => "image/svg+xml" })

    patch settings_brandfetch_path, params: { setting: { brandfetch_client_id: " id-123 " } }

    expect(Setting.current.brandfetch_client_id).to eq("id-123")
  end
end

RSpec.describe "A Company profile while the LLM key in use can't search", type: :request do
  include ActiveJob::TestHelper

  before do
    Setting.current.update!(llm_model: "gemini-3.5-flash-lite", gemini_api_key: "gem-spec")
    LlmKey.new(Setting.current, "gemini").cant_search!
  end

  it "says it needs billing on the key, links to the key, and isn't looked up on request" do
    company = Company.create!(name: "Northwind")
    opportunity = Opportunity.start!(stage: "applied", company:)
    clear_enqueued_jobs

    post company_profile_path(company), headers: { "HTTP_REFERER" => opportunity_path(opportunity) }

    expect(LookUpCompanyProfileJob).not_to have_been_enqueued
    expect(flash[:notice]).to eq("Company profile needs billing on your Gemini key.")

    get opportunity_path(opportunity)

    panel = Nokogiri::HTML(response.body).at_css("#company-profile")
    expect(panel.text.squish).to include("Company profile needs billing on your Gemini key.")
    expect(panel.at_css(%(a[href="#{settings_path(anchor: 'llm')}"]))).to be_present
    expect(panel.text).not_to include("Looking up")
  end
end

RSpec.describe "A Company made before an LLM key is saved", type: :request do
  it "shows no profile yet and offers to look it up, rather than saying it is being looked up" do
    opportunity = Opportunity.start!(stage: "applied", company: Company.create!(name: "Northwind"))

    get opportunity_path(opportunity)

    expect(response.body).to include("No profile yet. Save an LLM key in Settings to look it up.")
    expect(response.body).not_to include("Looking up Northwind")
    expect(response.body).to include("Look up again")
  end
end
