require "rails_helper"

# The copy of every key test outcome as Settings shows it, word for word, with its fix link
# (issue #113, docs/onboarding-spec.md sections 5 and 9). The key-test services are stubbed: their
# own specs cover how each outcome is reached.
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

  def result(outcome, subject, **facts) = KeyTestResult.new(outcome:, subject:, **facts)

  describe "Inbox" do
    def testing_finds(inbox_result)
      allow(InboxConnectionTest).to receive(:call).and_return(inbox_result)
    end

    it "tests a new Inbox's password as soon as it is added" do
      testing_finds(result(:connected, "fastmail", found: [ "INBOX", "Sent" ]))

      post settings_inboxes_path, params: { inbox: { provider: "fastmail", address: "owner@fastmail.example", app_password: "fm" } }

      expect(InboxConnectionTest).to have_received(:call).with(Inbox.sole)
      expect_result("inbox-#{Inbox.sole.id}", text: "Connected. Found Inbox and Sent.", saved_anyway: false)
    end

    it "tests a saved password at once" do
      inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.com")
      testing_finds(result(:connected, "gmail", found: [ "[Gmail]/All Mail" ]))

      patch settings_inbox_path(inbox), params: { inbox: { app_password: "abcd efgh ijkl mnop" } }

      expect(InboxConnectionTest).to have_received(:call).with(inbox)
      expect(inbox.reload.app_password).to eq("abcdefghijklmnop")
      expect_result("inbox-#{inbox.id}", text: "Connected. Found All Mail.", saved_anyway: false)
    end

    it "doesn't test when a save leaves the password as it was" do
      inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.com", app_password: "pw")
      allow(InboxConnectionTest).to receive(:call)

      patch settings_inbox_path(inbox), params: { inbox: { address: "owner@gmail.com", app_password: "" } }
      follow_redirect!

      expect(InboxConnectionTest).not_to have_received(:call)
      expect(result_in("inbox-#{inbox.id}")).to be_nil
    end

    refused = "[AUTHENTICATIONFAILED] Invalid credentials (Failure)"
    {
      "Gmail refusing a personal account" => [
        "gmail", :refused_gmail,
        "Gmail refused the login. Most likely the app password was mistyped or has been cancelled.",
        [ "Open App passwords", "https://myaccount.google.com/apppasswords" ]
      ],
      "Gmail refusing a work or school account" => [
        "gmail", :refused_ask_admin,
        "Gmail refused the login. Most likely the app password was mistyped or has been cancelled. " \
        "If this is a work or school account, your Google admin may block app passwords: ask them, or use another Inbox.",
        [ "Open App passwords", "https://myaccount.google.com/apppasswords" ]
      ],
      "Fastmail refusing" => [
        "fastmail", :refused_basic_plan,
        "Fastmail refused the login. Check you pasted the app password, not your Fastmail password. " \
        "Basic plans can't do this: upgrade, or use another Inbox.",
        [ "Create an app password for Fastmail", "https://www.fastmail.help/hc/articles/360058752854" ]
      ],
      "Yahoo refusing" => [
        "yahoo", :refused_app_password,
        "Yahoo refused the login. Check you pasted an app password, not your usual password.",
        [ "Create an app password for Yahoo", "https://help.yahoo.com/kb/SLN15241.html" ]
      ],
      "Proton's Bridge refusing" => [
        "proton", :refused_app_password,
        "Proton Mail (Bridge) refused the login. Check you pasted an app password, not your usual password.",
        [ "How Bridge works", "https://proton.me/support/mail/bridge/introduction-bridge" ]
      ],
      # Other IMAP server has no provider page to link to.
      "another IMAP server refusing" => [
        "other", :refused_app_password,
        "Other IMAP server refused the login. Check you pasted an app password, not your usual password.",
        nil
      ]
    }.each do |name, (provider, outcome, text, link)|
      it "shows #{name}, with the server's words and the fix" do
        inbox = Inbox.create!(provider:, address: "owner@example.com", app_password: "pw",
                              **(provider == "other" ? { host: "mail.example.com", port: 993 } : {}))
        testing_finds(result(outcome, provider, server_said: refused))

        post test_settings_inbox_path(inbox)

        expect_result("inbox-#{inbox.id}", text:, link:, server_said: refused)
      end
    end

    it "asks for the password again when the saved one can't be read, without saying it was saved" do
      inbox = Inbox.create!(provider: :icloud, address: "owner@icloud.com", app_password: "pw")
      testing_finds(result(:password_unreadable, "icloud"))

      post test_settings_inbox_path(inbox)

      expect_result("inbox-#{inbox.id}",
        text: "The saved app password can't be read, because the encryption keys changed. Enter it again.",
        link: [ "Create an app password for iCloud", "https://support.apple.com/102654" ], saved_anyway: false)
    end

    it "says when the server can't be reached" do
      inbox = Inbox.create!(provider: :icloud, address: "owner@icloud.com", app_password: "pw")
      testing_finds(result(:no_network, "icloud", server_said: "getaddrinfo failed"))

      post test_settings_inbox_path(inbox)

      expect_result("inbox-#{inbox.id}", text: "Couldn't reach iCloud. Check this computer is online, then Test again.",
                                          server_said: "getaddrinfo failed")
    end
  end

  describe "Brandfetch" do
    def testing_finds(brandfetch_result)
      allow(BrandfetchTest).to receive(:call).and_return(brandfetch_result)
    end

    it "tests a saved client ID at once: logos work" do
      testing_finds(result(:logos_work, "brandfetch"))

      patch settings_brandfetch_path, params: { setting: { brandfetch_client_id: " bf-id " } }

      expect(BrandfetchTest).to have_received(:call).with("bf-id", referer: "http://www.example.com/")
      expect(Setting.current.brandfetch_client_id).to eq("bf-id")
      expect_result("brandfetch", text: "Logos work.", saved_anyway: false)
    end

    {
      "client_id_invalid_signature" => "invalid client id",
      "client_id_required" => "no client id",
      "hotlink_blocked" => "hotlinking blocked",
      "quota_exceeded" => "quota exceeded",
      "HTTP 200 text/html" => "HTTP 200 text/html"
    }.each do |reason, words|
      it "shows Brandfetch rejecting the client ID with #{reason}" do
        testing_finds(result(:rejected, "brandfetch", server_said: reason))

        patch settings_brandfetch_path, params: { setting: { brandfetch_client_id: "bf-id" } }

        expect(Setting.current.brandfetch_client_id).to eq("bf-id")
        expect_result("brandfetch",
          text: "Brandfetch rejected this client ID (#{words}). Copy it again from the Brandfetch dashboard.",
          link: [ "Open Brandfetch", "https://developers.brandfetch.com/register" ], server_said: reason)
      end
    end

    it "tests again with the saved client ID, and says when Brandfetch can't be reached" do
      Setting.current.update!(brandfetch_client_id: "bf-id")
      testing_finds(result(:no_network, "brandfetch", server_said: "execution expired"))

      post test_settings_brandfetch_path

      expect(BrandfetchTest).to have_received(:call).with("bf-id", referer: "http://www.example.com/")
      expect_result("brandfetch", text: "Couldn't reach Brandfetch. Check this computer is online, then Test again.",
                                  server_said: "execution expired")
    end

    it "removes a blank client ID without testing" do
      Setting.current.update!(brandfetch_client_id: "bf-id")
      allow(BrandfetchTest).to receive(:call)

      patch settings_brandfetch_path, params: { setting: { brandfetch_client_id: "" } }
      follow_redirect!

      expect(BrandfetchTest).not_to have_received(:call)
      expect(Setting.current.brandfetch_client_id).to be_nil
      expect(result_in("brandfetch")).to be_nil
      expect(response.body).not_to include("Test again")
    end
  end
end
