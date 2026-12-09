require "rails_helper"

# Contact profiles spec, sections 4 and 10: one journey through finding a person on LinkedIn from
# their Interview row, on the scrubbed fixtures. The exact text and links are checked in
# spec/requests/possible_matches_spec.rb.
RSpec.describe "Possible matches on the Interview row", type: :system do
  include ActiveJob::TestHelper

  it "searches on its own, takes None of these, searches again by name only and confirms a stranger" do
    apify_setting
    company = Company.create!(name: "Northwind Freight")
    company.create_profile!(status: :found, linkedin_url: "https://www.linkedin.com/company/fixture-company-1")
    opportunity = Opportunity.start!(stage: "interviewing", company:)
    avery = Contact.create!(name: "Avery Blake", employer: company)
    Participant.create!(contact: avery, opportunity:, part: :interviewer)
    Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ avery ])

    visit opportunity_path(opportunity)
    within(".ir-person") { expect(page).to have_css(".pm-state").and have_no_button("Find on LinkedIn") }

    stub_apify_search(JSON.parse(file_fixture("apify/a-search-by-company.json").read))
    perform_enqueued_jobs
    expect_apify_run_deleted
    visit opportunity_path(opportunity)

    within(".ir-person") do
      expect(page).to have_css(".pm-list li", count: 1).and have_no_css(".pm-strangers")
      # LinkedIn's photo link can't load here, so the initials show.
      expect(page).to have_no_css("img.pm-av").and have_css(".pm-av-initials", text: "AB")
      click_button "None of these"
    end
    within(".ir-person") { expect(page).to have_no_css(".pm-list").and have_button("Search again") }

    company.profile.update!(linkedin_url: nil)
    WebMock.reset!
    stub_apify_search(JSON.parse(file_fixture("apify/e-search-name-only.json").read))
    within(".ir-person") { click_button "Search again" }
    within(".ir-person") { expect(page).to have_no_button("Search again") }
    perform_enqueued_jobs
    expect_apify_run_deleted
    visit opportunity_path(opportunity)

    within(".ir-person") do
      expect(page).to have_css(".pm-strangers")
      # fixture-1 was among those of None of these, so it is never offered again.
      expect(page).to have_css(".pm-list li", count: 9).and have_no_css(".pm-slug", text: %r{/fixture-1\z})
      within(find(".pm-list li", text: "linkedin.com/in/fixture-3")) { click_button "This is them" }
    end
    within(".ir-person") { expect(page).to have_css(".lp-state", text: "fixture-3").and have_no_css(".pm") }
    expect(avery.reload.profile.linkedin_url).to eq("https://www.linkedin.com/in/fixture-3")
    expect(LookUpContactProfileJob).to have_been_enqueued.with(avery.profile)
  end
end
