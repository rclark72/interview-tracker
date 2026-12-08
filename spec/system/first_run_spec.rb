require "rails_helper"

# The real-setup journey (onboarding spec, section 9): welcome, time zone, the LLM key passes, a
# Gmail Inbox connects, Company logos skipped, Start reading my mail, then the Backfill banner.
# Leaving on the way comes back to the same step. Only the "works" responses: failures are covered
# by request specs.
RSpec.describe "First run", type: :system do
  include ActiveJob::TestHelper

  let(:imap) { FakeImap.new }

  before { allow(Imap::Session).to receive(:connect).and_return(imap) }

  def step(title) = find(".setup-step", text: title, match: :first)
  def open_step = find(".setup-step.setup-now")

  it "walks a newcomer on an empty tracker through each step, with tests and help, back to where they left" do
    page.driver.browser.page.command("Emulation.setTimezoneOverride", timezoneId: "America/Chicago")
    stub_key_test_call("anthropic", { status: 200 }, search: false)
    stub_key_test_call("anthropic", { status: 200 }, search: true)

    visit root_path
    expect(page).to have_css("h1", text: "Set up your tracker")
    expect(page).to have_button("Try it with demo data", disabled: true)
    click_link "Set it up for real"

    within(open_step) do
      expect(page).to have_text("Time zone")
      expect(page).to have_select("Show times in", selected: "(GMT-06:00) Central Time (US & Canada)")
      click_button "Continue"
    end
    expect(Setting.current.time_zone).to eq("Central Time (US & Canada)")

    within(open_step) do
      expect(page).to have_text("What reading two months of mail cost on a real inbox of 2,500 emails")
      click_button "Got it"
    end

    within(open_step) do
      expect(page).to have_css("details[open] summary", text: "Where do I find this?")
      expect(page).to have_link("Open API keys", href: "https://platform.claude.com/keys/api-keys")
      fill_in "Anthropic API key", with: "sk-ant-spec"
      click_button "Save and test"
      expect(page).to have_text("Works. Reading mail and searching the web for Company profiles both passed.")
      expect(page).to have_field("Anthropic API key", placeholder: "Saved. Type a new one to replace it.")
    end

    # Leaving and coming back opens the same step.
    visit root_path
    click_link "Set it up for real"
    within(open_step) { click_button "Continue" }
    expect(step("LLM key")).to have_text("Anthropic key saved")

    within(open_step) do
      expect(page).to have_text("Work and school Google accounts often block app passwords")
      expect(page).to have_link("Open App passwords", href: "https://myaccount.google.com/apppasswords")
      fill_in "Address", with: "jordan.lee@gmail.com"
      fill_in "App password", with: "abcd efgh ijkl mnop"
      click_button "Save and test"
      expect(page).to have_text("Connected. Found All Mail.")
      click_button "Continue"
    end
    expect(step("First Inbox")).to have_text("jordan.lee@gmail.com connected")

    within(open_step) do
      expect(page).to have_link("Open Brandfetch")
      click_button "Skip for now"
    end
    expect(step("Company logos")).to have_text("Skipped").and have_button("Set up")

    expect(open_step).to have_css("h2", text: "Finish")
    expect(page).to have_text("4 of 5 done")

    within(open_step) do
      expect(page).to have_text("Finishing starts reading the last two months of jordan.lee@gmail.com. " \
                                "It takes a few minutes, and you can use the tracker while it runs.")
      expect(page).to have_no_text("Without an LLM key")
      click_button "Start reading my mail"
    end

    expect(page).to have_current_path(root_path)
    expect(page).to have_css(".banner", text: "Reading the last two months of jordan.lee@gmail.com…")
    expect(page).to have_text("Opportunities appear on the board as they're found.")
    expect(page).to have_no_text("Finish setting up")
    expect(SyncInboxesJob).to have_been_enqueued

    # The Backfill reads the mail; the LLM reads what passed the filter after it.
    imap.deliver("[Gmail]/All Mail", header: mail_header(message_id: "<call@acme>", subject: "Interview next week?"))
    imap.deliver("[Gmail]/All Mail", header: mail_header(message_id: "<offer@globex>", from: "sam@globex.example",
                                                         subject: "Your application"))
    imap.deliver("[Gmail]/All Mail", header: mail_header(message_id: "<sale@shop>", from: "news@shop.example",
                                                         subject: "Winter sale", list_unsubscribe: "<mailto:u@shop.example>"))
    perform_enqueued_jobs(only: SyncInboxesJob)

    visit root_path
    expect(page).to have_css(".banner", text: "Reading the last two months of jordan.lee@gmail.com… 1 of about 3 emails.")
  end
end
