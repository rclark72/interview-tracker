require "rails_helper"

RSpec.describe CompanyProfileLookup do
  let(:found) do
    { "found" => true, "name" => "Northwind Freight", "website" => "https://www.northwind.com",
      "linkedin_url" => "https://www.linkedin.com/company/northwind", "summary" => "Freight software for regional carriers.",
      "description" => "Northwind sells dispatch software to trucking firms.", "industry" => "Logistics software",
      "headcount" => "201-500", "headquarters" => "Chicago, IL", "founded_year" => 2016, "ownership" => "private",
      "total_funding" => "$120M", "last_round" => "Series C, $60M", "last_round_on" => "March 2026",
      "sources" => [ "https://www.northwind.com/about", "not a url", "https://www.crunchbase.com/organization/northwind" ] }
  end
  let(:colours) { [] }
  let(:brand_colour) { ->(website) { colours << website; "#1d5fd1" } }
  let(:now) { Time.zone.parse("2026-12-08 09:00") }

  before { llm_setting }

  def look_up(company)
    described_class.new(brand_colour:, clock: -> { now }).call(company)
  end

  def company_with_domain(domain)
    Company.new(name: "Northwind Freight").tap { _1.add_domain(domain) }.tap(&:save!)
  end

  it "asks the model in use to search the web at most 5 times, anchored on the email domains" do
    stub_anthropic(anthropic_body(found))

    look_up(company_with_domain("northwind.com"))

    body = anthropic_request_body
    expect(body["tools"]).to include(hash_including("name" => "web_search", "max_uses" => 5))
    expect(body.to_json).to include("Northwind Freight", "Its people email from: northwind.com")
  end

  # ADR 0001: at most 5 searches a lookup. OpenAI takes the cap on the response, not the tool.
  it "caps an OpenAI lookup at 5 tool calls" do
    key_test_setting("openai")
    stub_request(:post, LlmSpecHelpers::OPENAI_URL).to_return(llm_answer("openai", found))

    look_up(company_with_domain("northwind.com"))

    expect(WebMock).to have_requested(:post, LlmSpecHelpers::OPENAI_URL).with { |request|
      JSON.parse(request.body)["max_tool_calls"] == 5 && web_search_request?("openai", request)
    }
  end

  it "fills the Company profile from the answer, with the homepage's colour" do
    stub_anthropic(anthropic_body(found))

    profile = look_up(company_with_domain("northwind.com"))

    expect(profile.reload).to have_attributes(
      status: "found", looked_up_by: "domain", looked_up_at: now, failure_reason: nil,
      website: "https://www.northwind.com", summary: "Freight software for regional carriers.",
      headcount: "201-500", founded_year: 2016, ownership: "private", total_funding: "$120M",
      last_round: "Series C, $60M", last_round_on: "March 2026", brand_colour: "#1d5fd1",
      sources: [ "https://www.northwind.com/about", "https://www.crunchbase.com/organization/northwind" ]
    )
    expect(colours).to eq([ "https://www.northwind.com" ])
    expect(profile.company.flags).to be_empty
  end

  it "flags a website that is none of the Company's email domains" do
    stub_anthropic(anthropic_body(found.merge("website" => "https://northwind.io")))
    company = company_with_domain("northwind.com")

    look_up(company)

    expect(company.flags.sole).to have_attributes(change_kind: "profile", reason: "profile_website_mismatch",
                                                  after_value: "https://northwind.io", email: nil)
  end

  it "flags a lookup by name alone" do
    stub_anthropic(anthropic_body(found))
    company = Company.create!(name: "Northwind Freight")

    look_up(company)

    expect(anthropic_request_body.to_json).to include("Only the name is known.")
    expect(company.profile).to have_attributes(looked_up_by: "name")
    expect(company.flags.sole.reason).to eq("profile_by_name")
  end

  it "looks up from the website the owner gave, without a Flag" do
    stub_anthropic(anthropic_body(found.merge("website" => "https://northwind.io")))
    company = Company.create!(name: "Northwind Freight")
    company.profile.update!(given_website: "northwind.io")

    look_up(company)

    expect(anthropic_request_body.to_json).to include("Its website: northwind.io")
    expect(company.profile).to have_attributes(looked_up_by: "website", status: "found")
    expect(company.flags).to be_empty
  end

  it "says so when nothing was found, and drops an old profile's facts" do
    stub_anthropic(anthropic_body(found.merge("found" => false)))
    company = company_with_domain("northwind.com")
    company.profile.update!(summary: "Old", website: "https://old.example")

    profile = look_up(company)

    expect(profile).to have_attributes(status: "not_found", summary: nil, website: nil)
    expect(profile.failure_reason).to include("Nothing reliable")
  end

  it "replaces the open Flag of an earlier lookup" do
    stub_anthropic(anthropic_body(found))
    company = Company.create!(name: "Northwind Freight")
    look_up(company)
    look_up(company)

    expect(company.flags.count).to eq(1)
  end

  it "never adds the website as an email domain" do
    stub_anthropic(anthropic_body(found))
    company = Company.create!(name: "Northwind Freight")

    look_up(company)

    expect(company.reload.domain_names).to be_empty
  end
end
