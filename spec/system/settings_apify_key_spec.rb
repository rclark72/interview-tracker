require "rails_helper"

# The copy of each outcome is checked word for word in spec/requests/apify_key_settings_spec.rb.
RSpec.describe "Apify key in Settings", type: :system do
  it "saves a wrong key, then a key that works, tests it again and removes it" do
    stub_apify_key_test_refused

    visit settings_path
    within("#apify") do
      fill_in "Apify key", with: "apify_api_wrong"
      click_button "Save"
    end
    within("#apify") { expect(page).to have_css(".key-test-bad").and have_css(".status-failing") }
    expect(ApifyKey.new(Setting.current)).to have_attributes(saved?: true, failure: :wrong_key)

    stub_apify_key_test(limit: 5, spent: 1.25)
    within("#apify") do
      fill_in "Apify key", with: ApifySpecHelpers::KEY
      click_button "Save"
    end
    within("#apify") { expect(page).to have_css(".key-test-ok").and have_css(".status-connected") }
    expect(Setting.current.apify_api_key).to eq(ApifySpecHelpers::KEY)

    within("#apify") { click_button "Test again" }
    within("#apify") { expect(page).to have_css(".key-test-ok").and have_button("Test again") }
    expect(WebMock).to have_requested(:get, "#{ApifySpecHelpers::API}/users/me/limits").twice

    within("#apify") { click_button "Remove" }
    within("#apify") { expect(page).to have_no_button("Test again") }
    expect(ApifyKey.saved?).to be(false)
  end
end
