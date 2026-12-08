require "rails_helper"

# The checklist's key steps: provider choices, "Where do I find this?" open above the fields, and
# Save and test running the same tests as Settings (#118, #119). The test services are stubbed:
# their own specs cover each outcome, and spec/requests/*key_tests_spec.rb its copy.
RSpec.describe "Setup checklist keys", type: :request do
  def page = Nokogiri::HTML(response.body)
  def open_step = page.at_css(".setup-step.setup-now")
  def help = open_step.at_css("details.setup-help")
  def button(node, text) = node.css("button, input[type=submit]").find { (_1.text.presence || _1["value"]).strip == text }

  def show_checklist
    follow_redirect! while response.redirect?
  end

  describe "LLM key" do
    before do
      Setting.current.open_setup_step!("llm")
      allow(LlmKeyTest).to receive(:call) { |provider| LlmKeyTest::Result.new(provider:, outcome: :works) }
    end

    it "offers each provider with its model and two-month cost, and opens the help above the key" do
      get setup_path

      expect(open_step.css(".setup-choice .setup-opt").map { _1.text.squish }).to eq([
        "Anthropic Claude Haiku 5.5, about $1.60 for two months",
        "OpenAI GPT-6 Luna, about $1.60 for two months",
        "Gemini Gemini 3.5 Flash-Lite, about $3 for two months"
      ])
      expect(help["open"]).not_to be_nil
      expect(help.at_css("summary").text).to eq("Where do I find this?")
      expect(help.css("a").map { [ _1.text, _1["href"] ] }).to include([ "Open API keys", "https://platform.claude.com/keys/api-keys" ])
      expect(open_step.at_css("label[for=setup_llm_key]").text).to eq("Anthropic API key")
      expect(open_step.css("details.setup-help, #setup_llm_key").map(&:name)).to eq(%w[details input])
    end

    it "sets the model in use when the owner chooses a provider" do
      patch setup_llm_path, params: { provider: "gemini" }
      show_checklist

      expect(Setting.current.llm_model).to eq("gemini-3.5-flash-lite")
      expect(open_step.at_css("label[for=setup_llm_key]").text).to eq("Gemini API key")
      expect(help.text.squish).to include("On the free tier, Google may use and have reviewers read the emails sent through this key; billing stops that.")
    end

    it "keeps the model picked in Settings when the owner saves a key for the provider already in use" do
      Setting.current.update!(llm_model: "gemini-3.1-flash-lite")

      patch setup_llm_path, params: { provider: "gemini", key: "AIza-typed" }

      expect(Setting.current).to have_attributes(llm_model: "gemini-3.1-flash-lite", gemini_api_key: "AIza-typed")
    end

    it "saves and tests the key, shows the result below it, and shows it as saved" do
      patch setup_llm_path, params: { key: " sk-ant-typed " }
      show_checklist

      expect(Setting.current.anthropic_api_key).to eq("sk-ant-typed")
      expect(LlmKeyTest).to have_received(:call).with("anthropic").once
      expect(open_step.at_css(".key-test").text.squish).to start_with("Works.")
      expect(open_step.at_css("#setup_llm_key")["placeholder"]).to eq("Saved. Type a new one to replace it.")
      expect(response.body).not_to include("sk-ant-typed")

      post test_setup_llm_path
      show_checklist
      expect(LlmKeyTest).to have_received(:call).with("anthropic").twice
    end

    it "keeps a key that fails its test, and lets the owner Continue with it" do
      allow(LlmKeyTest).to receive(:call) { |provider| LlmKeyTest::Result.new(provider:, outcome: :wrong_key) }

      patch setup_llm_path, params: { key: "sk-ant-wrong" }
      show_checklist

      expect(open_step.at_css(".key-test").text.squish).to include(
        "Anthropic doesn't recognise this key.", "Saved anyway, so you can Test again without pasting it."
      )
      post continue_setup_step_path("llm")
      show_checklist
      expect(Setting.current.setup_step_state("llm")).to eq("done")
      expect(page.at_css("#setup-llm").text.squish).to include("Anthropic key saved")
    end

    # As in Settings (Setting#llm_key_tested!): the result sets the key's status, and a pass catches up.
    it "records each test's result as the key's status, catching up when it passes" do
      allow(LlmKeyTest).to receive(:call) { |provider| LlmKeyTest::Result.new(provider:, outcome: :no_credits) }
      patch setup_llm_path, params: { key: "sk-ant-empty" }

      expect(Setting.current).to have_attributes(llm_key_failing?: true, llm_key_failure: :no_credits)
      expect(LlmKeyCatchUpJob).not_to have_been_enqueued

      allow(LlmKeyTest).to receive(:call) { |provider| LlmKeyTest::Result.new(provider:, outcome: :works) }
      post test_setup_llm_path

      expect(Setting.current).to have_attributes(llm_key_failing?: false, llm_key_can_search: :yes)
      expect(LlmKeyCatchUpJob).to have_been_enqueued.once
    end
  end

  describe "First Inbox" do
    def result(outcome, subject, **facts) = KeyTestResult.new(outcome:, subject:, **facts)

    before { Setting.current.open_setup_step!("inbox") }

    it "offers every provider, warns before the fields, and opens the provider's help" do
      get setup_path

      expect(open_step.css(".setup-choice .setup-opt").map { _1.text.squish }).to eq(Inbox::PROVIDER_NAMES.values)
      expect(open_step.css(".provider-warning, details.setup-help, #setup_inbox_address").map(&:name)).to eq(%w[p details input])
      expect(open_step.at_css(".provider-warning").text.squish).to start_with("Work and school Google accounts often block app passwords")
      expect(help.css("a").map { _1["href"] }).to include("https://myaccount.google.com/apppasswords")

      get setup_path(provider: "yahoo")
      expect(help.text.squish).to include(
        "Turn on 2-Step Verification, then open Account Security, External connections, Create app password.",
        "not Incognito"
      )
      expect(help.at_css("a")["href"]).to eq("https://login.yahoo.com/account/security")
      expect(open_step.at_css(".provider-warning")).to be_nil

      get setup_path(provider: "aol")
      expect(help.at_css("a")["href"]).to eq("https://login.aol.com/account/security")
      expect(help.text).not_to include("Incognito")

      get setup_path(provider: "proton")
      expect(help.css("li").map { _1.text.squish }).to eq([
        "Bridge must be running on this Mac. Paste the password Bridge shows for this address, not your Proton password. How Bridge works"
      ])
      expect(help.at_css("a")["href"]).to eq("https://proton.me/support/mail/bridge/introduction-bridge")

      get setup_path(provider: "other")
      expect(open_step.text).to include("Use the server, port and app password your mail provider gives for IMAP.")
      expect(open_step.at_css("#setup_inbox_host")).to be_present
    end

    it "saves and tests the Inbox, shows the result below it and the password as saved, then continues" do
      allow(InboxConnectionTest).to receive(:call).and_return(result(:connected, "gmail", found: [ "[Gmail]/All Mail" ]))

      post setup_inboxes_path, params: { inbox: { provider: "gmail", address: "owner@gmail.com", app_password: "abcd efgh ijkl mnop" } }
      show_checklist

      inbox = Inbox.sole
      expect(inbox).to have_attributes(provider: "gmail", address: "owner@gmail.com", app_password: "abcdefghijklmnop")
      expect(InboxConnectionTest).to have_received(:call).with(inbox)
      expect(open_step.at_css(".key-test").text.squish).to eq("Connected. Found All Mail.")
      expect(open_step.at_css("#setup_inbox_app_password")["placeholder"]).to eq("Saved. Type a new one to replace it.")

      inbox.connected!
      post continue_setup_step_path("inbox")
      show_checklist
      expect(page.at_css("#setup-inbox").text.squish).to include("owner@gmail.com connected", "Change")
    end

    it "names the cause of a refusal, keeps the password, and tests it again" do
      refused = result(:refused_ask_admin, "gmail", server_said: "[AUTHENTICATIONFAILED] Invalid credentials (Failure)")
      allow(InboxConnectionTest).to receive(:call).and_return(refused)

      post setup_inboxes_path, params: { inbox: { provider: "gmail", address: "jordan@work.example", app_password: "wrong" } }
      show_checklist

      expect(open_step.at_css(".key-test").text.squish).to include(
        "If this is a work or school account, your Google admin may block app passwords",
        "The server said: [AUTHENTICATIONFAILED] Invalid credentials (Failure)",
        "Saved anyway, so you can Test again without pasting it."
      )
      expect(open_step.at_css(".provider-warning").text).to include("This looks like a work or school account.")

      post test_setup_inbox_path(Inbox.sole)
      show_checklist
      expect(InboxConnectionTest).to have_received(:call).twice
    end

    it "lets an Other IMAP server Inbox clear its optional server fields" do
      inbox = Inbox.create!(provider: :other, address: "me@mail.example", host: "imap.mail.example", port: 993,
                            login: "me", sent_mailbox: "Sent Items")

      patch setup_inbox_path(inbox), params: { inbox: { address: "", app_password: "", host: "imap.mail.example", port: "993",
                                                        security: "tls", login: "", sent_mailbox: "" } }

      expect(inbox.reload).to have_attributes(address: "me@mail.example", login: "", sent_mailbox: "")
    end

    it "shows the errors of an Inbox that can't be saved" do
      post setup_inboxes_path, params: { inbox: { provider: "other", address: "me@mail.example", app_password: "pw" } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(open_step.at_css(".form-errors").text).to include("Host can't be blank")
      expect(Inbox.count).to eq(0)
    end
  end

  describe "Company logos" do
    before { Setting.current.open_setup_step!("logos") }

    it "helps find a client ID, saves and tests it, and shows the result below it" do
      allow(BrandfetchTest).to receive(:call).and_return(KeyTestResult.new(outcome: :logos_work, subject: "brandfetch"))
      get setup_path

      expect(help.css("a").map { _1["href"] }).to eq([ "https://developers.brandfetch.com/register" ])
      expect(open_step.at_css("label[for=setup_brandfetch_client_id]").text).to eq("Brandfetch client ID")

      patch setup_brandfetch_path, params: { client_id: " bf-typed " }
      show_checklist

      expect(Setting.current.brandfetch_client_id).to eq("bf-typed")
      expect(BrandfetchTest).to have_received(:call).with("bf-typed", referer: "http://www.example.com/")
      expect(open_step.at_css(".key-test").text.squish).to eq("Logos work.")

      post test_setup_brandfetch_path
      show_checklist
      expect(BrandfetchTest).to have_received(:call).twice

      post continue_setup_step_path("logos")
      show_checklist
      expect(page.at_css("#setup-logos").text.squish).to include("Client ID saved")
    end

    it "keeps a client ID Brandfetch rejects" do
      rejected = KeyTestResult.new(outcome: :rejected, subject: "brandfetch", server_said: "client_id_invalid_signature")
      allow(BrandfetchTest).to receive(:call).and_return(rejected)

      patch setup_brandfetch_path, params: { client_id: "bf-wrong" }
      show_checklist

      expect(Setting.current.brandfetch_client_id).to eq("bf-wrong")
      expect(open_step.at_css(".key-test").text.squish).to include(
        "Brandfetch rejected this client ID (invalid client id).", "Saved anyway, so you can Test again without pasting it."
      )
    end
  end
end
