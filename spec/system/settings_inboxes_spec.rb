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

  it "shows the server fields only for Other IMAP server, with the chosen provider's help" do
    visit settings_path
    within("#new-inbox") do
      select "iCloud", from: "Provider"
      expect(page).to have_link("Create an app password for iCloud", href: "https://support.apple.com/102654")
      expect(page).to have_no_field("IMAP server")

      select "Proton Mail (Bridge)", from: "Provider"
      expect(page).to have_text("Bridge must be running on this Mac")

      select "Other IMAP server", from: "Provider"
      fill_in "Address", with: "me@work.example"
      fill_in "IMAP server", with: "mail.work.example"
      fill_in "Port", with: "143"
      select "STARTTLS", from: "Connection security"
      fill_in "App password", with: "pw"
      click_button "Add Inbox"
    end

    expect(page).to have_text("me@work.example added.")
    expect(Inbox.other.sole).to have_attributes(host: "mail.work.example", port: 143, security: "starttls")
    expect(page).to have_field("IMAP server", with: "mail.work.example")
  end
end
