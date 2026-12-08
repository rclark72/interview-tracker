require "rails_helper"

RSpec.describe InboxConnectionTest do
  let(:inbox) { Inbox.create!(provider: :fastmail, address: "owner@fastmail.example", app_password: "secret") }

  def test_with(server)
    InboxConnectionTest.call(inbox, connect: ->(i, &block) { Imap::Session.open(i, client: ->(*) { server }, &block) })
  end

  it "logs in, opens each mailbox read-only, and marks the Inbox connected, clearing a failure" do
    inbox.failing!("Invalid credentials")
    server = FakeImap.new

    result = test_with(server)

    expect(result).to have_attributes(ok?: true, message: "Connected to Fastmail as owner@fastmail.example.")
    expect(server.commands).to eq(%i[login examine examine logout disconnect])
    expect(inbox.reload).to have_attributes(status: "connected", last_error: nil)
  end

  it "marks the Inbox failing when the login is refused" do
    result = test_with(FakeImap.new(refuse_login: "[AUTHENTICATIONFAILED] Invalid credentials"))

    expect(result).to have_attributes(ok?: false, message: include("refused the login"))
    expect(inbox.reload).to have_attributes(status: "failing", last_error: include("Invalid credentials"))
  end

  it "leaves the status alone when the server can't be reached" do
    result = InboxConnectionTest.call(inbox, connect: ->(*) { raise SocketError, "getaddrinfo failed" })

    expect(result).to have_attributes(ok?: false, message: "Couldn't check Fastmail: getaddrinfo failed")
    expect(inbox.reload).to be_not_set_up
  end

  it "marks the Inbox failing when its saved password can't be decrypted" do
    inbox
    allow_any_instance_of(Inbox).to receive(:app_password).and_raise(ActiveRecord::Encryption::Errors::Decryption)

    result = test_with(FakeImap.new)

    expect(result).not_to be_ok
    expect(inbox.reload).to have_attributes(status: "failing", last_error: include("Enter it again"))
  end
end
