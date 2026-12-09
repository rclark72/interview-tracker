require "rails_helper"

RSpec.describe "Apify key in Settings", type: :system do
  it "saves a wrong key, then a key that works, tests it again and removes it" do
    stub_apify_key_test_refused

    visit settings_path
    within("#apify") do
      fill_in "Apify key", with: "apify_api_wrong"
      click_button "Save"
    end
    within("#apify") do
      expect(page).to have_text("Apify doesn't recognise this key.").and have_text("Failing")
      expect(page).to have_link("Open API keys", href: ApifyKey::CONSOLE_KEYS_URL)
    end

    stub_apify_key_test(limit: 5, spent: 1.25)
    within("#apify") do
      fill_in "Apify key", with: ApifySpecHelpers::KEY
      click_button "Save"
    end
    within("#apify") { expect(page).to have_text("Works. $3.75 of $5.00 left this month.").and have_text("Working") }
    expect(Setting.current.apify_api_key).to eq(ApifySpecHelpers::KEY)

    within("#apify") { click_button "Test again" }
    expect(page).to have_text("Works. $3.75 of $5.00 left this month.")
    expect(WebMock).to have_requested(:get, "#{ApifySpecHelpers::API}/users/me/limits").twice

    within("#apify") { click_button "Remove" }
    expect(page).to have_text("Apify key removed.")
    within("#apify") { expect(page).to have_no_button("Test again") }
    expect(ApifyKey.saved?).to be(false)
  end
end
