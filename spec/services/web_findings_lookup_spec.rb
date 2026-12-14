require "rails_helper"

# Contact profiles spec, section 6: web findings about a Contact, from a hand-written answer in
# Anthropic's shape (section 12). The answer's search blocks follow
# https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-search-tool; its sources are on
# example.com.
RSpec.describe WebFindingsLookup do
  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  # LinkedIn's record says they were at Harbor Logistics before Northwind Freight.
  let(:raw) do
    { "experience" => [
      { "position" => "Head of Dispatch", "companyName" => "Northwind Freight", "endDate" => { "text" => "Present" } },
      { "position" => "Routing Lead", "companyName" => "Harbor Logistics", "endDate" => { "text" => "Mar 2025" } }
    ] }
  end
  let(:profile) do
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                            name: "Avery Blake", current_title: "Head of Dispatch", current_company_name: "Northwind Freight", raw:)
  end

  before { llm_setting }

  def look_up = described_class.call(profile)

  it "keeps professional findings whose source names both the person and their current or past Company" do
    stub_anthropic(recorded_answer("anthropic_avery_blake_web_findings"))

    look_up

    expect(profile.reload).to have_attributes(web_findings_status: "found")
    expect(profile.web_findings).to eq([
      { "text" => "Spoke at Freight Tech Conf 2026 on scaling dispatch at Northwind Freight.",
        "url" => "https://conf.example.com/2026/talks/dispatch-at-scale" },
      { "text" => "Guest on a logistics podcast about truck routing while at Harbor Logistics.",
        "url" => "https://podcast.example.com/episodes/142" }
    ])
  end

  it "drops findings that aren't professional work, whose source doesn't name their Company, or that have no source URL" do
    stub_anthropic(recorded_answer("anthropic_avery_blake_web_findings"))

    look_up

    urls = profile.reload.web_findings.map { _1["url"] }
    expect(urls).not_to include("https://blog.example.com/avery-blake/sourdough", "https://news.example.com/2026/freight-software-roundup")
    expect(profile.web_findings.map { _1["text"] }).not_to include("Maintains a route-planning library.")
  end

  it "drops a finding whose line isn't short" do
    finding = { source_url: "https://conf.example.com/2026/talks/dispatch-at-scale", kind: "talk",
                names_person: true, names_company: true }
    short = "Spoke at Freight Tech Conf 2026 on scaling dispatch at Northwind Freight."
    long = "Spoke at Freight Tech Conf 2026 about #{'how Northwind Freight scaled its dispatch desk across regions, ' * 4}"
    stub_anthropic(anthropic_body({ findings: [ finding.merge(text: long), finding.merge(text: short) ] }))

    look_up

    expect(profile.reload.web_findings.map { _1["text"] }).to eq([ short ])
  end

  it "replaces the findings an earlier lookup kept" do
    profile.update!(web_findings: [ { "text" => "An old talk.", "url" => "https://old.example.com/talk" } ])
    stub_anthropic(anthropic_body({ findings: [] }))

    look_up

    expect(profile.reload).to have_attributes(web_findings: [], web_findings_status: "found")
  end

  it "keeps nothing for a profile that changed to another LinkedIn page while it searched" do
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return do
      ContactProfile.where(id: profile.id).update_all(linkedin_url: "https://www.linkedin.com/in/fixture-2")
      llm_answer("anthropic", recorded_answer("anthropic_avery_blake_web_findings"))
    end

    look_up

    expect(profile.reload.web_findings).to be_nil
  end

  # The stronger model is asked for (section 12), with the saved key, and the web search is capped at 3.
  describe "the stronger model and the cap of 3 searches" do
    it "asks Claude Sonnet 5.5, capping the search tool at 3 uses, anchored on the name and current Company" do
      stub_anthropic(anthropic_body({ findings: [] }))

      look_up

      body = anthropic_request_body
      expect(body["model"]).to eq("claude-sonnet-5-5")
      expect(body["tools"]).to include(hash_including("name" => "web_search", "max_uses" => 3))
      expect(body.to_json).to include("Avery Blake", "Northwind Freight", "Harbor Logistics")
    end  end
end
