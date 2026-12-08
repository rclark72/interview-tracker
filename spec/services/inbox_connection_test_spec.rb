require "rails_helper"

RSpec.describe InboxConnectionTest do
  let(:inbox) { Inbox.create!(provider: :fastmail, address: "owner@fastmail.example", app_password: "secret") }

  def test_with_for(inbox, server)
    InboxConnectionTest.call(inbox, connect: ->(i, &block) { Imap::Session.open(i, client: ->(*) { server }, &block) })
  end

  def test_with(server) = test_with_for(inbox, server)

  it "logs in, opens each mailbox read-only, and marks the Inbox connected, clearing a failure" do
    inbox.failing!("Invalid credentials")
    server = FakeImap.new

    result = test_with(server)

    expect(result).to have_attributes(ok?: true, outcome: :connected, subject: "fastmail", found: %w[INBOX Sent])
    expect(server.commands).to eq(%i[login examine examine logout disconnect])
    expect(inbox.reload).to have_attributes(status: "connected", last_error: nil)
  end

  # What each provider's server answers a refused login with: the text of its NO. Addresses here
  # aren't @gmail.com, so Gmail's is a Workspace account.
  refusals = {
    "gmail" => [ "[AUTHENTICATIONFAILED] Invalid credentials (Failure)", :refused_ask_admin ],
    "fastmail" => [ "[AUTHENTICATIONFAILED] Authentication failed", :refused_basic_plan ],
    "yahoo" => [ "[AUTHENTICATIONFAILED] LOGIN Invalid credentials", :refused_app_password ],
    "aol" => [ "[AUTHENTICATIONFAILED] LOGIN Invalid credentials", :refused_app_password ],
    "icloud" => [ "[AUTHENTICATIONFAILED] Authentication failed.", :refused_app_password ],
    "zoho" => [ "[AUTHENTICATIONFAILED] Invalid credentials", :refused_app_password ],
    "proton" => [ "[AUTHENTICATIONFAILED] Invalid username or password", :refused_app_password ],
    "other" => [ "[AUTHENTICATIONFAILED] Authentication failed.", :refused_app_password ]
  }.freeze

  it "has a refusal for every provider" do
    expect(refusals.keys).to match_array(Inbox::PROVIDERS.keys)
  end

  refusals.each do |provider, (server_text, cause)|
    it "names the likely cause when #{Inbox::PROVIDER_NAMES[provider]} refuses the login, keeping what the server said" do
      inbox = Inbox.create!(provider:, address: "owner@#{provider}.example", app_password: "secret",
                            **(provider == "other" ? { host: "mail.work.example", port: 993 } : {}))

      result = test_with_for(inbox, FakeImap.new(refuse_login: server_text))

      expect(result).to have_attributes(ok?: false, outcome: cause, subject: provider, server_said: server_text)
      expect(inbox.reload).to have_attributes(status: "failing", last_error: server_text)
    end
  end

  %w[owner@gmail.com Owner@GoogleMail.com].each do |address|
    it "doesn't send #{address}, a personal Gmail account, to a Google admin" do
      inbox = Inbox.create!(provider: :gmail, address:, app_password: "secret")

      result = test_with_for(inbox, FakeImap.new(refuse_login: "[AUTHENTICATIONFAILED] Invalid credentials (Failure)"))

      expect(result).to have_attributes(outcome: :refused_gmail, server_said: "[AUTHENTICATIONFAILED] Invalid credentials (Failure)")
    end
  end

  [ SocketError.new("getaddrinfo failed"), Errno::ECONNREFUSED.new, Net::OpenTimeout.new ].each do |error|
    it "tells no network apart and leaves the status alone (#{error.class})" do
      result = InboxConnectionTest.call(inbox, connect: ->(*) { raise error })

      expect(result).to have_attributes(ok?: false, outcome: :no_network, subject: "fastmail", server_said: error.message)
      expect(inbox.reload).to be_not_set_up
    end
  end

  it "marks the Inbox failing when its saved password can't be decrypted" do
    inbox
    allow_any_instance_of(Inbox).to receive(:app_password).and_raise(ActiveRecord::Encryption::Errors::Decryption)

    result = test_with(FakeImap.new)

    expect(result).to have_attributes(ok?: false, outcome: :password_unreadable, subject: "fastmail")
    expect(inbox.reload).to have_attributes(status: "failing", last_error: include("Enter it again"))
  end
end
