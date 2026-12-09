require "rails_helper"

# Contact profiles spec, sections 7 and 10: the exact text and links of an Interviewer brief on the
# Interview row ("Brief for this {kind}" above the "LinkedIn profile" fold, open on the next
# proposed or scheduled Interview), its states, and Rewrite.
RSpec.describe "Interviewer briefs", type: :request do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company:) }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  let!(:done) { Interview.create!(opportunity:, kind: :phone_screen, status: :done, starts_at: 1.week.ago, contacts: [ contact ]) }
  let!(:technical) { Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ contact ]) }
  let(:talk) { "https://conf.example.com/2026/talks/dispatch-at-scale" }
  let(:profile) do
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                            name: "Avery Blake", raw: apify_record("a-full-profile"), web_findings_status: :found,
                            web_findings: [ { "text" => "Spoke at Freight Tech Conf 2026.", "url" => talk } ])
  end
  let(:content) do
    { "who_they_are" => [ "Head of Dispatch at Northwind Freight since June 2023." ],
      "common_ground" => [ { "text" => "You were both at Harbor Logistics.", "url" => nil } ],
      "likely_to_probe" => [ { "text" => "Scaling dispatch to more regions.", "url" => talk } ],
      "openers" => [ { "text" => "What changed since your talk?", "url" => talk }, { "text" => "What would I own first?", "url" => nil } ] }
  end

  before do
    apify_setting
    llm_setting
    clear_enqueued_jobs
  end

  def brief_on(interview, **attributes)
    InterviewerBrief.create!(interview:, contact_profile: profile, status: :written, model: "claude-sonnet-5-5",
                             written_at: Time.zone.local(2026, 12, 8, 10), content:, **attributes)
  end

  def page = Nokogiri::HTML(response.body)
  def fold(interview) = page.css(".ir").find { _1.at_css(".ir-lines b").text == interview.kind.humanize }.at_css("details.ib")

  it "shows the brief above the LinkedIn profile, open on the next proposed or scheduled Interview, with its sources linked" do
    brief_on(technical)
    brief_on(done)

    get opportunity_path(opportunity)

    brief = fold(technical)
    expect(brief).to have_attribute("open")
    expect(brief.at_css("summary").text).to eq("Brief for this technical")
    expect(brief.next_element.at_css("summary").text).to eq("LinkedIn profile")
    expect(brief.css("h4").map(&:text)).to eq([ "Who they are", "Common ground", "Likely to probe", "Openers" ])
    expect(brief.css("li").map { _1.text.squish }).to eq([
      "Head of Dispatch at Northwind Freight since June 2023.", "You were both at Harbor Logistics.",
      "Scaling dispatch to more regions. conf.example.com ↗", "What changed since your talk? conf.example.com ↗", "What would I own first?"
    ])
    expect(brief.css("li a").map { _1["href"] }).to eq([ talk, talk ])
    expect(brief.at_css(".ib-written").text.squish).to eq("Written 8 Dec 2026 Rewrite")
    expect(fold(done)).not_to have_attribute("open")
    expect(fold(done).at_css("summary").text).to eq("Brief for this phone screen")
    expect(fold(done).at_css(".ib-written").text.squish).to eq("Written 8 Dec 2026")
  end

  it "says where to add the Owner profile in place of common ground when written without one" do
    brief_on(technical, content: content.merge("common_ground" => nil))

    get opportunity_path(opportunity)

    note = fold(technical).at_css(".ib-owner")
    expect(note.text.squish).to eq("Add your LinkedIn URL in Settings to see common ground")
    expect(note.at_css("a")["href"]).to eq(settings_path(anchor: "owner-profile"))
    expect(fold(technical).css("h4").map(&:text)).not_to include("Common ground")
  end

  it "leaves common ground out when there is none" do
    brief_on(technical, content: content.merge("common_ground" => []))

    get opportunity_path(opportunity)

    expect(fold(technical).css("h4").map(&:text)).to eq([ "Who they are", "Likely to probe", "Openers" ])
    expect(fold(technical).at_css(".ib-owner")).to be_nil
  end

  it "says it is writing the brief, over what it said before, and while the web findings are still looked up" do
    brief_on(technical, status: :writing)
    profile.update!(web_findings_status: :looking_up)
    other = Interview.create!(opportunity:, kind: :onsite, status: :proposed)
    InterviewContact.insert_all!([ { interview_id: other.id, contact_id: contact.id } ])

    get opportunity_path(opportunity)

    expect(fold(technical).at_css(".ib-state").text.squish).to eq("Writing the brief. Reload in a minute or so.")
    expect(fold(technical).css("h4")).to be_present
    expect(fold(other).at_css(".ib-state").text.squish).to eq("Writing the brief. Reload in a minute or so.")
  end

  it "says LLM key failing while it waits for the key, linking to it" do
    brief_on(technical, status: :waiting_for_key, content: nil)

    get opportunity_path(opportunity)

    state = fold(technical).at_css(".ib-state")
    expect(state.text.squish).to eq("LLM key failing. The brief is written once it works. Fix it in Settings")
    expect(state.at_css("a")["href"]).to eq(settings_path(anchor: "llm"))
  end

  it "says it couldn't write the brief, with Rewrite" do
    brief_on(technical, status: :failed, content: nil)

    get opportunity_path(opportunity)

    expect(fold(technical).at_css(".ib-state").text.squish).to eq("Couldn't write the brief Rewrite")
  end

  it "keeps showing a brief once the Apify key is removed, as its Contact profile does (section 9)" do
    brief_on(technical)
    Setting.current.update!(apify_api_key: nil)

    get opportunity_path(opportunity)

    expect(fold(technical)).to be_present
  end

  describe "Rewrite" do
    it "writes the brief again in the background" do
      brief = brief_on(technical)

      patch interviewer_brief_path(brief), headers: { "HTTP_REFERER" => opportunity_path(opportunity) }

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(brief.reload).to be_writing
      expect(WriteInterviewerBriefJob).to have_been_enqueued.with(brief)
    end

    it "is not offered on a done or cancelled Interview, which keeps its brief as it was" do
      cancelled = Interview.create!(opportunity:, kind: :onsite, status: :cancelled, contacts: [ contact ])
      briefs = [ brief_on(done), brief_on(cancelled, status: :failed) ]

      briefs.each { patch interviewer_brief_path(_1), headers: { "HTTP_REFERER" => opportunity_path(opportunity) } }

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(briefs.map { _1.reload.status }).to eq(%w[written failed])
      expect(WriteInterviewerBriefJob).not_to have_been_enqueued
    end

    it "is not available in the Demo" do
      brief = brief_on(technical)
      Setting.current.update!(demo_loaded: true)

      patch interviewer_brief_path(brief)

      expect(brief.reload).to be_written
      expect(WriteInterviewerBriefJob).not_to have_been_enqueued
    end
  end
end
