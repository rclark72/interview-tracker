require "rails_helper"

RSpec.describe "Settings Inboxes", type: :system do
  let(:server) { FakeImap.new }

  before { allow(Imap::Session).to receive(:connect).and_return(server) }

  it "adds a second Gmail Inbox, tests it, pauses one with mail and resumes it" do
    used = Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "secret")
    Email.create!(email_attributes(inbox: used))

    visit settings_path
    within("#new-inbox") do
      select "Gmail", from: "Provider"
      fill_in "Address", with: "work@gmail.example"
      fill_in "App password", with: "work-pass"
      click_button "Add Inbox"
    end
    expect(page).to have_text("work@gmail.example added.")
    added = Inbox.find_by!(address: "work@gmail.example")

    within("#inbox-#{added.id}") { click_button "Test connection" }
    expect(page).to have_text("Connected to Gmail as work@gmail.example.")
    expect(added.reload).to be_connected

    within("#inbox-#{used.id}") { click_button "Pause" }
    expect(page).to have_text("owner@gmail.example paused.")
    within("#inbox-#{used.id}") do
      expect(page).to have_text("Paused").and have_no_button("Remove")
      click_button "Resume"
    end
    expect(page).to have_text("owner@gmail.example resumed.")
    expect(used.reload).not_to be_paused

    within("#inbox-#{added.id}") { click_button "Remove" }
    expect(page).to have_text("work@gmail.example removed.")
    expect(Inbox.exists?(added.id)).to be(false)
  end
end
