require "rails_helper"

# The blocked-Finish journey (onboarding spec, section 9): the Inbox is refused, Finish shows its
# blocked state, Finish later opens the tracker with "N of 6 steps left", and Resume reopens the
# checklist at the first step still left.
RSpec.describe "Blocked Finish", type: :system do
  include ActiveJob::TestHelper

  before do
    allow(Imap::Session).to receive(:connect)
      .and_return(FakeImap.new(refuse_login: "[AUTHENTICATIONFAILED] Invalid credentials (Failure)"))
  end

  def open_step = find(".setup-step.setup-now")

  it "leaves setup for later without a connected Inbox and resumes at the first step left" do
    visit root_path
    click_link "Set it up for real"
    within(open_step) { click_button "Continue" }
    within(open_step) { click_button "Got it" }
    within(open_step) { click_button "Skip for now" }

    within(open_step) do
      fill_in "Address", with: "jordan.lee@gmail.com"
      fill_in "App password", with: "abcd efgh ijkl mnop"
      click_button "Save and test"
      expect(page).to have_text("refused the login")
      click_button "Continue"
    end
    within(open_step) { click_button "Skip for now" }

    within(open_step) do
      expect(page).to have_css("h2", text: "Finish")
      expect(page).to have_text("Finishing needs one connected Inbox. Without one there's nothing to read.")
      expect(page).to have_button("Add a different Inbox")
      expect(page).to have_button("Try it with demo data meanwhile", disabled: true) # wired in #124
      expect(page).to have_text("Saved keys and passwords are kept either way.")
      expect(page).to have_no_button("Start reading my mail")
      click_button "Finish later"
    end

    expect(page).to have_current_path(root_path)
    expect(page).to have_css(".banner", text: "Finish setting up: 4 of 6 steps left (next: LLM key). Resume or try it with demo data.")
    expect(SyncInboxesJob).not_to have_been_enqueued
    expect(Setting.current.setup_finished_at).to be_nil

    # The tracker stays open: no going back to the welcome.
    visit root_path
    expect(page).to have_css(".banner", text: "Finish setting up")

    # The LLM key, skipped, comes first; the refused Inbox is left too and opens after it.
    within(".banner", text: "Finish setting up") { click_button "Resume" }
    expect(open_step).to have_css("h2", text: "LLM key")
    within(open_step) { click_button "Skip for now" }
    expect(open_step).to have_css("h2", text: "First Inbox")
    expect(open_step).to have_field("Address", with: "jordan.lee@gmail.com")
  end
end
