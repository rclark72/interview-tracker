require "rails_helper"

RSpec.describe Inbox do
  it "keeps the app password encrypted and the address normalized" do
    inbox = Inbox.create!(provider: :gmail, address: " Owner@Gmail.Example ", app_password: "abcd efgh ijkl mnop")

    expect(inbox.reload).to have_attributes(address: "owner@gmail.example", app_password: "abcdefghijklmnop")
    expect(Inbox.connection.select_value("SELECT app_password FROM inboxes")).not_to include("abcd")
    expect(inbox).to be_not_set_up
  end

  it "reads All Mail on Gmail, and INBOX plus Sent on Fastmail" do
    expect(Inbox.new(provider: :gmail)).to have_attributes(host: "imap.gmail.com", mailboxes: [ "[Gmail]/All Mail" ])
    expect(Inbox.new(provider: :fastmail)).to have_attributes(host: "imap.fastmail.com", mailboxes: %w[INBOX Sent])
    expect(Inbox.new(provider: :yahoo)).not_to be_valid
  end

  it "clears a failure when a new password is saved, and only polls Inboxes with a password that wasn't refused" do
    failing = Inbox.create!(provider: :gmail, address: "a@gmail.example", app_password: "old")
    failing.failing!("Invalid credentials")
    blank = Inbox.create!(provider: :fastmail, address: "b@fastmail.example")

    expect(Inbox.pollable).to be_empty
    failing.update!(app_password: "new one")

    expect(failing.reload).to have_attributes(status: "not_set_up", last_error: nil)
    expect(Inbox.pollable).to contain_exactly(failing)
    expect(blank).not_to be_password_saved
  end

  it "keeps its address once mail has been read from it" do
    inbox = Inbox.create!(provider: :fastmail, address: "owner@fastmail.example")
    inbox.update!(address: "other@fastmail.example")
    Email.create!(email_attributes(inbox:))

    expect(inbox.update(address: "third@fastmail.example")).to be(false)
    expect(inbox.errors[:address]).to include("can't change once mail has been read from it")
  end
end
