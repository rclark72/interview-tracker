require "rails_helper"

# The demo journey (onboarding spec, section 9): Try it with demo data, the demo banner on the
# board, Reset demo with fresh dates, then Set it up for real, which opens the checklist showing
# the saved LLM key as saved. Only the "works" responses.
RSpec.describe "Demo", type: :system do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  def open_step = find(".setup-step.setup-now")
  def demo_banner = find(".banner-demo")

  it "tries the demo part-way through setup, resets it, then sets up for real where the owner left" do
    page.driver.browser.page.command("Emulation.setTimezoneOverride", timezoneId: "America/Chicago")
    stub_key_test_call("anthropic", { status: 200 }, search: false)
    stub_key_test_call("anthropic", { status: 200 }, search: true)

    visit root_path
    click_link "Set it up for real"
    within(open_step) { click_button "Continue" }
    within(open_step) { click_button "Got it" }
    within(open_step) do
      fill_in "Anthropic API key", with: "sk-ant-spec"
      click_button "Save and test"
      expect(page).to have_text("Works.")
    end

    # Still an empty tracker, so the welcome offers the demo.
    visit root_path
    click_button "Try it with demo data"

    expect(page).to have_current_path(root_path)
    expect(demo_banner).to have_text("Demo: made-up data, nothing syncs.")
    expect(demo_banner).to have_button("Reset demo").and have_button("Set it up for real")
    expect(demo_banner).to have_no_button("Dismiss")
    expect(page).to have_no_text("Finish setting up")
    expect(page).to have_css(".card", text: "Meta")
    expect(Setting.current.time_zone).to eq("Central Time (US & Canada)")

    click_button "Sync now"
    expect(page).to have_text("Nothing syncs in the demo.")

    loaded_latest = Email.maximum(:sent_at)
    Opportunity.joins(:company).where(companies: { name: "Meta" }).sole.destroy!
    visit root_path
    expect(page).to have_no_css(".card", text: "Meta")

    travel 3.days do
      accept_confirm(/Reset the demo\?/) { within(demo_banner) { click_button "Reset demo" } }
      expect(page).to have_css(".card", text: "Meta")
      expect(demo_banner).to have_text("Demo: made-up data, nothing syncs.")
    end
    expect(Email.maximum(:sent_at)).to be > loaded_latest + 2.days

    accept_confirm(/Set it up for real\?/) { within(demo_banner) { click_button "Set it up for real" } }

    expect(page).to have_current_path(setup_path)
    expect(page).to have_no_css(".banner-demo")
    expect(open_step).to have_css("h2", text: "LLM key")
    expect(open_step).to have_field("Anthropic API key", placeholder: "Saved. Type a new one to replace it.")
    expect(Opportunity.count).to eq(0)
  end
end
