require "rails_helper"

# The copy of each key test's result as Settings shows it, word for word (issue #113), and that
# saving an Inbox password or a Brandfetch client ID runs its test at once.
RSpec.describe "Settings key tests", type: :request do
  def result_in(form_id)
    Nokogiri::HTML(response.body).at_css("##{form_id} .key-test")
  end

  def expect_result(form_id, text:, link: nil, server_said: nil, saved_anyway: true)
    follow_redirect! if response.redirect?
    shown = result_in(form_id)
    expect(shown).to be_present
    expect(shown.at_css("b").text).to eq(text)
    expect(shown.at_css("a")&.then { [ _1.text, _1["href"] ] }).to eq(link)
    expect(shown.at_css(".server-said")&.text).to eq(server_said && "The server said: #{server_said}")
    expect(shown.text.squish.end_with?("Saved anyway, so you can Test again without pasting it.")).to be(saved_anyway)
  end

  describe "Inbox" do
    def refusing(text) = FakeImap.new(refuse_login: text)

    it "tests a new Inbox's password as soon as it is added, and shows it connected" do
      allow(Imap::Session).to receive(:connect).and_return(FakeImap.new)

      post settings_inboxes_path, params: { inbox: { provider: "fastmail", address: "owner@fastmail.example", app_password: "fm" } }

      inbox = Inbox.sole
      expect(inbox.reload).to be_connected
      expect_result("inbox-#{inbox.id}", text: "Connected to Fastmail as owner@fastmail.example.", saved_anyway: false)
    end

    it "tests a saved password at once, and names Gmail's likely cause and fix" do
      inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.example")
      allow(Imap::Session).to receive(:connect).and_return(refusing("[AUTHENTICATIONFAILED] Invalid credentials (Failure)"))

      patch settings_inbox_path(inbox), params: { inbox: { app_password: "abcd efgh ijkl mnop" } }

      expect(inbox.reload).to have_attributes(app_password: "abcdefghijklmnop", status: "failing")
      expect_result("inbox-#{inbox.id}",
        text: "Gmail refused the login. Most likely the app password was mistyped or has been cancelled. " \
              "If this is a work or school account, your Google admin may block app passwords: ask them, or use another Inbox.",
        link: [ "Open App passwords", "https://myaccount.google.com/apppasswords" ],
        server_said: "[AUTHENTICATIONFAILED] Invalid credentials (Failure)")
    end

    it "names Fastmail's Basic plan" do
      allow(Imap::Session).to receive(:connect).and_return(refusing("[AUTHENTICATIONFAILED] Authentication failed"))

      post settings_inboxes_path, params: { inbox: { provider: "fastmail", address: "owner@fastmail.example", app_password: "fm" } }

      expect_result("inbox-#{Inbox.sole.id}",
        text: "Fastmail refused the login. Check you pasted the app password, not your Fastmail password. " \
              "Basic plans can't do this: upgrade, or use another Inbox.",
        link: [ "Create an app password for Fastmail", "https://www.fastmail.help/hc/articles/360058752854" ],
        server_said: "[AUTHENTICATIONFAILED] Authentication failed")
    end

    it "asks any other provider's owner to check it was an app password" do
      inbox = Inbox.create!(provider: :yahoo, address: "owner@yahoo.example", app_password: "pw")
      allow(Imap::Session).to receive(:connect).and_return(refusing("[AUTHENTICATIONFAILED] LOGIN Invalid credentials"))

      post test_settings_inbox_path(inbox)

      expect_result("inbox-#{inbox.id}",
        text: "Yahoo refused the login. Check you pasted an app password, not your usual password.",
        link: [ "Create an app password for Yahoo", "https://help.yahoo.com/kb/SLN15241.html" ],
        server_said: "[AUTHENTICATIONFAILED] LOGIN Invalid credentials")
    end

    it "says when the server can't be reached" do
      inbox = Inbox.create!(provider: :icloud, address: "owner@icloud.example", app_password: "pw")
      allow(Imap::Session).to receive(:connect).and_raise(SocketError, "getaddrinfo failed")

      post test_settings_inbox_path(inbox)

      expect_result("inbox-#{inbox.id}", text: "Couldn't reach iCloud. Check this computer is online, then Test again.",
                                          server_said: "getaddrinfo failed")
    end

    it "doesn't test when a save leaves the password as it was" do
      inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "pw")
      expect(Imap::Session).not_to receive(:connect)

      patch settings_inbox_path(inbox), params: { inbox: { address: "owner@gmail.example", app_password: "" } }
      follow_redirect!

      expect(result_in("inbox-#{inbox.id}")).to be_nil
      expect(inbox.reload).to be_not_set_up
    end
  end

  describe "Brandfetch" do
    let(:logo) { "https://cdn.brandfetch.io/domain/brandfetch.com?c=bf-id" }

    it "tests a saved client ID at once: logos work" do
      stub_request(:get, logo).to_return(status: 200, headers: { "Content-Type" => "image/webp" }, body: "img")

      patch settings_brandfetch_path, params: { setting: { brandfetch_client_id: " bf-id " } }

      expect(Setting.current.brandfetch_client_id).to eq("bf-id")
      expect_result("brandfetch", text: "Logos work.", saved_anyway: false)
    end

    {
      "client_id_invalid_signature" => [ 403, "invalid client ID" ],
      "client_id_required" => [ 302, "no client ID" ],
      "hotlink_blocked" => [ 302, "hotlinking blocked" ],
      "quota_exceeded" => [ 429, "quota exceeded" ]
    }.each do |reason, (status, words)|
      it "shows Brandfetch rejecting the client ID with #{reason}, and keeps it" do
        stub_request(:get, logo).to_return(status:, headers: { "x-bf-error" => reason })

        patch settings_brandfetch_path, params: { setting: { brandfetch_client_id: "bf-id" } }

        expect(Setting.current.brandfetch_client_id).to eq("bf-id")
        expect_result("brandfetch",
          text: "Brandfetch rejected this client ID (#{words}). Copy it again from the Brandfetch dashboard.",
          link: [ "Open Brandfetch", "https://developers.brandfetch.com/register" ], server_said: reason)
      end
    end

    it "tests again with the saved client ID, and says when Brandfetch can't be reached" do
      Setting.current.update!(brandfetch_client_id: "bf-id")
      stub_request(:get, logo).to_timeout

      post test_settings_brandfetch_path

      expect_result("brandfetch", text: "Couldn't reach Brandfetch. Check this computer is online, then Test again.",
                                  server_said: "execution expired")
    end

    it "removes a blank client ID without testing" do
      Setting.current.update!(brandfetch_client_id: "bf-id")

      patch settings_brandfetch_path, params: { setting: { brandfetch_client_id: "" } }
      follow_redirect!

      expect(Setting.current.brandfetch_client_id).to be_nil
      expect(result_in("brandfetch")).to be_nil
      expect(response.body).not_to include("Test again")
    end
  end
end
