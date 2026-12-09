require "rails_helper"

# Contact profiles spec, sections 4, 5 and 10: one journey through a Contact profile on an
# Interview row, on the scrubbed fixtures. The exact text and links are checked in
# spec/requests/contact_profiles_spec.rb.
RSpec.describe "A Contact profile from a pasted LinkedIn URL", type: :system do
  include ActiveJob::TestHelper

  it "pastes their URL, shows the profile with its photo, looks it up again and throws it away as not them" do
    apify_setting
    company = Company.create!(name: "Northwind Freight")
    opportunity = Opportunity.start!(stage: "interviewing", company:)
    avery = Contact.new(employer: company).tap { _1.add_address("avery@northwind.example") }.tap(&:save!)
    Participant.create!(contact: avery, opportunity:, part: :interviewer)
    Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ avery ])
    clear_enqueued_jobs

    visit opportunity_path(opportunity)
    person = find(".ir-person")
    within(person) do
      fill_in "Paste their LinkedIn URL", with: "https://www.linkedin.com/company/fixture-company-1"
      click_button "Look up"
    end
    within(".ir-person") { expect(page).to have_css(".lp-refused") }
    expect(LookUpContactProfileJob).not_to have_been_enqueued

    within(".ir-person") do
      fill_in "Paste their LinkedIn URL", with: "uk.linkedin.com/in/fixture-1/"
      click_button "Look up"
    end
    within(".ir-person") { expect(page).to have_css(".lp-state").and have_no_css("form.lp-paste") }

    stub_apify_profile(apify_record("c-full-profile-hidden-last-name"))
    stub_profile_photo("https://example.com/fixture-9", body: file_fixture("contact-photo.png").binread, content_type: "image/png")
    perform_enqueued_jobs
    expect_apify_run_deleted
    visit opportunity_path(opportunity)

    within(".ir-person") do
      expect(page).to have_text("Avery X.")
      expect(page).to have_css(".ir-slot", text: "Invented headline 1")
      expect(page).to have_css("img.ir-av")
      expect(page.evaluate_script("document.querySelector('img.ir-av').naturalWidth")).to be > 0
      find("details.lp summary").click
      expect(page).to have_css(".lp-experience li", count: 6).and have_css(".lp-skills li", count: 10)
      click_button "Look up again"
    end
    within(".ir-person") { expect(page).to have_css(".lp-state").and have_css(".ir-slot", text: "Invented headline 1") }

    WebMock.reset!
    stub_apify_profile(apify_record("c-full-profile-hidden-last-name").merge("headline" => "A newer headline",
                                                                             "profilePicture" => nil, "photo" => nil))
    perform_enqueued_jobs
    expect_apify_run_deleted
    visit opportunity_path(opportunity)

    within(".ir-person") do
      expect(page).to have_css(".ir-slot", text: "A newer headline").and have_no_css("img.ir-av")
      find("details.lp summary").click
      expect(page).to have_css(".lp-elsewhere", text: "Invented companyName 1")
      within(".lp-elsewhere") { accept_confirm { click_button "Not them" } }
    end
    within(".ir-person") { expect(page).to have_css("form.lp-paste").and have_no_css("details.lp") }
    expect(ContactProfile.count).to eq(0)
    expect(avery.rejected_linkedin_urls.pluck(:linkedin_url)).to eq([ "https://www.linkedin.com/in/fixture-1" ])
  end
end
