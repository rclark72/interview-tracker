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

    expect(result).to have_attributes(ok?: true, outcome: :connected, message: "Connected to Fastmail as owner@fastmail.example.")
    expect(server.commands).to eq(%i[login examine examine logout disconnect])
    expect(inbox.reload).to have_attributes(status: "connected", last_error: nil)
  end

  # What each provider's server answers a refused login with: the text of its NO.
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

      result = InboxConnectionTest.call(inbox, connect: ->(i, &block) {
        Imap::Session.open(i, client: ->(*) { FakeImap.new(refuse_login: server_text) }, &block)
      })

      expect(result).to have_attributes(ok?: false, outcome: cause, server_said: server_text)
      expect(inbox.reload).to have_attributes(status: "failing", last_error: server_text)
    end
  end

  [ SocketError.new("getaddrinfo failed"), Errno::ECONNREFUSED.new, Net::OpenTimeout.new ].each do |error|
    it "tells no network apart and leaves the status alone (#{error.class})" do
      result = InboxConnectionTest.call(inbox, connect: ->(*) { raise error })

      expect(result).to have_attributes(ok?: false, outcome: :no_network)
      expect(inbox.reload).to be_not_set_up
    end
  end

  it "marks the Inbox failing when its saved password can't be decrypted" do
    inbox
    allow_any_instance_of(Inbox).to receive(:app_password).and_raise(ActiveRecord::Encryption::Errors::Decryption)

    result = test_with(FakeImap.new)

    expect(result).not_to be_ok
    expect(inbox.reload).to have_attributes(status: "failing", last_error: include("Enter it again"))
  end
end
