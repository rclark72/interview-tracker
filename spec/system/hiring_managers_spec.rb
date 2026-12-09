require "rails_helper"

# Contact profiles spec, sections 4 and 10: one journey through finding a hiring manager on no
# Interview from the Company panel's People list, on the scrubbed fixtures. The exact text and
# links are checked in spec/requests/possible_matches_spec.rb.
RSpec.describe "Hiring managers in the People list", type: :system do
  include ActiveJob::TestHelper

  it "searches a hiring manager on their own, confirms the match and shows their profile, and leaves a closed Opportunity's alone" do
    apify_setting
    company = Company.create!(name: "Northwind Freight")
    company.create_profile!(status: :found, linkedin_url: "https://www.linkedin.com/company/fixture-company-1")
    opportunity = Opportunity.start!(stage: "applied", company:)
    avery = Contact.create!(name: "Avery Blake", employer: company)
    Participant.create!(contact: avery, opportunity:, part: :hiring_manager)

    stub_apify_search(JSON.parse(file_fixture("apify/a-search-by-company.json").read))
    perform_enqueued_jobs
    expect_apify_run_deleted
    visit opportunity_path(opportunity)

    expect(page).to have_no_css(".ir-person")
    within(".pl-person", text: "Avery Blake") do
      expect(page).to have_css(".pm-list li", count: 1)
      within(find(".pm-list li", text: "linkedin.com/in/fixture-1")) { click_button "This is them" }
    end
    within(".pl-person", text: "Avery Blake") { expect(page).to have_css(".lp-state", text: "fixture-1").and have_no_css(".pm") }

    WebMock.reset!
    stub_apify_profile(apify_record("a-full-profile"))
    stub_profile_photo("https://example.com/fixture-9")
    perform_enqueued_jobs(only: LookUpContactProfileJob)
    expect_apify_run_deleted
    visit opportunity_path(opportunity)

    within(".pl-person", text: "Avery Blake") do
      expect(page).to have_css(".pl-slot", text: "Invented headline 1").and have_no_css(".lp-state")
      find("details.lp summary").click
      expect(page).to have_css(".lp-experience li").and have_button("Look up again").and have_button("Not them")
      expect(page).to have_no_text("Brief")
    end

    closed = Opportunity.start!(stage: "rejected", company:)
    jo = Contact.create!(name: "Jo Park", employer: company)
    Participant.create!(contact: jo, opportunity: closed, part: :hiring_manager)
    expect(SearchLinkedinJob).not_to have_been_enqueued
    visit opportunity_path(closed)

    within(".pl-person", text: "Jo Park") { expect(page).to have_no_css(".pm").and have_no_css(".pl-slot") }
    expect(jo.reload.linkedin_search).to be_nil
  end
end
