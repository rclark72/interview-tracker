require "rails_helper"

# Contact profiles spec, sections 7 and 10: one journey through an Interviewer brief on an Interview
# row, from hand-written answers. The exact text and links are checked in
# spec/requests/interviewer_briefs_spec.rb.
RSpec.describe "An Interviewer brief on the Interview", type: :system do
  include ActiveJob::TestHelper

  it "writes the brief once the Contact profile arrives, shows it open on the next Interview, and rewrites it" do
    apify_setting
    llm_setting
    company = Company.create!(name: "Northwind Freight")
    opportunity = Opportunity.start!(stage: "interviewing", company:, role_title: "Senior Backend Engineer")
    avery = Contact.create!(name: "Avery Blake", employer: company)
    Participant.create!(contact: avery, opportunity:, part: :interviewer)
    Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ avery ])
    clear_enqueued_jobs
    stub_apify_profile(apify_record("a-full-profile"))
    stub_profile_photo("https://example.com/fixture-9")
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return do |request|
      findings = request.body.include?("names_company")
      llm_answer("anthropic", recorded_answer(findings ? "anthropic_avery_blake_web_findings" : "anthropic_avery_blake_brief_without_owner_profile"))
    end

    perform_enqueued_jobs { ContactProfile.paste!(avery, "https://www.linkedin.com/in/fixture-1") }
    visit opportunity_path(opportunity)

    within(".ir-person") do
      expect(page).to have_css("details.ib[open] h4", text: "Likely to probe")
      expect(page).to have_css("details.ib li a[href='https://conf.example.com/2026/talks/dispatch-at-scale']")
      expect(page).to have_css(".ib-owner a[href='#{settings_path(anchor: 'owner-profile')}']")
      expect(page).to have_css("details.lp:not([open])")
      click_button "Rewrite"
    end
    within(".ir-person") { expect(page).to have_css(".ib-state").and have_css("details.ib h4", text: "Openers") }
    expect(InterviewerBrief.sole).to be_writing

    OwnerProfile.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2", status: :found,
                         raw: apify_record("c-full-profile-hidden-last-name"))
    WebMock.reset!
    stub_anthropic(recorded_answer("anthropic_avery_blake_brief"))
    perform_enqueued_jobs
    visit opportunity_path(opportunity)

    within(".ir-person") do
      expect(page).to have_css("details.ib h4", text: "Common ground").and have_no_css(".ib-state")
      expect(page).to have_no_css(".ib-owner")
    end
  end
end
