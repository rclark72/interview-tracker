require "rails_helper"

# Contact profiles spec, section 3: one journey through the Owner profile in Settings, on the
# scrubbed fixtures. The exact text and links are checked in spec/requests/owner_profile_spec.rb.
RSpec.describe "The Owner profile in Settings", type: :system do
  include ActiveJob::TestHelper

  it "saves Your LinkedIn URL, shows the Owner profile with its photo, waits on a failing key, looks it up again and clears it" do
    apify_setting
    clear_enqueued_jobs

    visit settings_path
    within("#owner-profile") do
      fill_in "Your LinkedIn URL", with: "https://www.linkedin.com/company/fixture-company-1"
      click_button "Save"
    end
    within("#owner-profile") { expect(page).to have_css(".op-refused") }
    expect(LookUpOwnerProfileJob).not_to have_been_enqueued

    within("#owner-profile") do
      fill_in "Your LinkedIn URL", with: "uk.linkedin.com/in/fixture-1/"
      click_button "Save"
    end
    within("#owner-profile") { expect(page).to have_css(".op-state").and have_no_button("Look up again") }

    stub_apify_profile(apify_record("a-full-profile"))
    stub_profile_photo("https://example.com/fixture-9", body: file_fixture("contact-photo.png").binread, content_type: "image/png")
    perform_enqueued_jobs
    expect_apify_run_deleted
    visit settings_path

    within("#owner-profile") do
      expect(page).to have_field("Your LinkedIn URL", with: "https://www.linkedin.com/in/fixture-1")
      expect(page).to have_text("Avery Blake").and have_text("Invented headline 1")
      expect(page).to have_css("img.ir-av")
      expect(page).to have_no_css(".op-state")
    end

    WebMock.reset!
    stub_apify_failure(:no_credits)
    within("#owner-profile") { click_button "Look up again" }
    within("#owner-profile") { expect(page).to have_css(".op-state") }
    perform_enqueued_jobs
    visit settings_path
    within("#owner-profile") do
      expect(page).to have_css(".op-state[data-state=waiting_for_key]")
      expect(page).to have_text("Avery Blake")
    end

    within("#owner-profile") do
      fill_in "Your LinkedIn URL", with: ""
      click_button "Save"
    end
    within("#owner-profile") { expect(page).to have_no_text("Avery Blake") }
    expect(OwnerProfile.current).to be_nil
  end
end
