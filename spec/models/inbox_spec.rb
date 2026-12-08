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
end
