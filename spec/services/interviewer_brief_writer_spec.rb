require "rails_helper"

# Contact profiles spec, section 7: an Interviewer brief, from hand-written answers in Anthropic's
# shape (section 12), sources on example.com.
RSpec.describe InterviewerBriefWriter do
  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company:, role_title: "Senior Backend Engineer") }
  let(:interview) { Interview.create!(opportunity:, kind: :technical, status: :proposed, notes: "System design, 60 minutes") }
  let(:talk) { "https://conf.example.com/2026/talks/dispatch-at-scale" }
  let(:avery) do
    raw = { "headline" => "Head of Dispatch at Northwind Freight", "about" => "I make trucks arrive on time.",
            "experience" => [
              { "position" => "Head of Dispatch", "companyName" => "Northwind Freight", "description" => "Runs the dispatch desk.",
                "startDate" => { "text" => "Jun 2023" }, "endDate" => { "text" => "Present" } },
              { "position" => "Routing Lead", "companyName" => "Harbor Logistics", "startDate" => { "text" => "Mar 2019" },
                "endDate" => { "text" => "May 2023" } }
            ],
            "education" => [ { "schoolName" => "Lakeside University", "degree" => "BSc", "fieldOfStudy" => "Mathematics" } ],
            "skills" => [ { "name" => "Route planning" }, { "name" => "Python" } ] }
    profile_for("Avery Blake", "fixture-1", raw, web_findings: [ { "text" => "Spoke at Freight Tech Conf 2026 on scaling dispatch.", "url" => talk } ])
  end

  before { llm_setting }

  def profile_for(name, slug, raw, web_findings: [])
    contact = Contact.create!(name:, employer: company)
    interview.interview_contacts.create!(contact:)
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/#{slug}", slug:, status: :found, name:,
                            headline: raw["headline"], raw:, web_findings:, web_findings_status: :found)
  end

  def owner_profile!
    OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2", status: :found, name: "Robin Park",
                         headline: "Backend Engineer", raw: {
                           "experience" => [ { "position" => "Software Engineer", "companyName" => "Harbor Logistics",
                                               "startDate" => { "text" => "Jan 2019" }, "endDate" => { "text" => "Dec 2022" } } ],
                           "education" => [ { "schoolName" => "Lakeside University" } ]
                         })
  end

  def write(profile) = described_class.call(InterviewerBrief.create!(interview:, contact_profile: profile, status: :writing))

  it "writes the four sections with the stronger model, with common ground from the Owner profile" do
    owner_profile!
    stub_anthropic(recorded_answer("anthropic_avery_blake_brief"))

    brief = write(avery)

    expect(brief.reload).to have_attributes(status: "written", model: "claude-sonnet-5-5", written_at: be_within(1.minute).of(Time.current))
    expect(brief.who_they_are.size).to eq(2)
    expect(brief.common_ground.size).to eq(2)
    expect(brief.likely_to_probe.size).to eq(3)
    expect(brief.openers.size).to eq(3)
    body = anthropic_request_body
    expect(body["model"]).to eq("claude-sonnet-5-5")
    expect(body.to_json).to include("Robin Park", "Harbor Logistics", "Senior Backend Engineer", "System design, 60 minutes",
                                    "Runs the dispatch desk.", "Lakeside University", talk)
  end

  it "links a bullet to its source only when the source is one of the Contact profile's web findings" do
    owner_profile!
    stub_anthropic(recorded_answer("anthropic_avery_blake_brief"))

    brief = write(avery)

    expect(brief.likely_to_probe.map { _1["url"] }).to eq([ talk, nil, nil ])
    expect(brief.openers.map { _1["url"] }).to eq([ talk, nil, nil ])
  end

  it "has no common ground without an Owner profile, and sends none" do
    stub_anthropic(recorded_answer("anthropic_avery_blake_brief_without_owner_profile"))

    brief = write(avery)

    expect(brief.reload).to have_attributes(status: "written", common_ground: nil)
    expect(brief).to be_without_owner_profile
    expect(anthropic_request_body.to_json).not_to include("Robin Park")
  end

  it "writes a talent acquisition brief about screening topics for someone in recruiting" do
    owner_profile!
    jordan = profile_for("Jordan Lee", "fixture-3", { "headline" => "Senior Technical Recruiter at Northwind Freight",
                                                      "experience" => [ { "position" => "Senior Technical Recruiter",
                                                                          "companyName" => "Northwind Freight",
                                                                          "endDate" => { "text" => "Present" } } ] })
    stub_anthropic(recorded_answer("anthropic_jordan_lee_talent_acquisition_brief"))

    brief = write(jordan)

    expect(brief.reload.common_ground).to eq([])
    expect(brief.likely_to_probe.size).to eq(4)
    expect(anthropic_request_body.to_json).to include("Senior Technical Recruiter")
  end

  # One small spec per provider (section 12): the stronger model is asked for, with the saved key.
  describe "the stronger model" do
    it "asks GPT-6.2 Sol" do
      key_test_setting("openai")
      stub_request(:post, LlmSpecHelpers::OPENAI_URL).to_return(llm_answer("openai", { who_they_are: [ "Head of Dispatch." ] }))

      brief = write(avery)

      expect(brief.reload).to have_attributes(status: "written", model: "gpt-6.2-sol")
      expect(WebMock).to have_requested(:post, LlmSpecHelpers::OPENAI_URL).with { JSON.parse(_1.body)["model"] == "gpt-6.2-sol" }
    end

    it "asks Gemini 3.6 Flash" do
      key_test_setting("gemini")
      url = "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent"
      stub_request(:post, url).to_return(llm_answer("gemini", { who_they_are: [ "Head of Dispatch." ] }))

      brief = write(avery)

      expect(brief.reload).to have_attributes(status: "written", model: "gemini-3.6-flash")
      expect(WebMock).to have_requested(:post, url)
    end
  end

  it "replaces what an earlier brief said" do
    owner_profile!
    stub_anthropic(recorded_answer("anthropic_avery_blake_brief"))
    brief = InterviewerBrief.create!(interview:, contact_profile: avery, status: :writing, model: "claude-sonnet-5-5",
                                     written_at: 1.week.ago, content: { "who_they_are" => [ "1", "2", "3" ] })

    described_class.call(brief)

    expect(brief.reload.who_they_are.size).to eq(2)
    expect(brief.written_at).to be > 1.minute.ago
  end
end
