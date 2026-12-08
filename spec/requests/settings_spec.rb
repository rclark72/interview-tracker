require "rails_helper"

RSpec.describe "Settings", type: :request do
  let(:server) { FakeImap.new }

  before do
    allow(Imap::Session).to receive(:connect).and_return(server)
    # Saving an LLM key tests it; spec/requests/llm_key_tests_spec.rb covers what that shows.
    allow(LlmKeyTest).to receive(:call) { |provider| LlmKeyTest::Result.new(provider:, outcome: :works, reason: nil) }
  end

  it "shows an Add an Inbox form and the LLM, with a banner asking for a key" do
    # Past first run, which an empty tracker would otherwise open (spec/requests/first_run_redirect_spec.rb).
    Setting.current.update!(setup_finished_at: Time.current)
    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Add an LLM key to start reading your mail.")

    get settings_path

    expect(response.body).to include("Add an Inbox", "Gmail", "Fastmail", "Anthropic API key", "Model in use")
  end

  it "adds any number of Inboxes, several from one provider, and never shows a saved secret again" do
    Setting.current.update!(setup_finished_at: Time.current)
    post settings_inboxes_path, params: { inbox: { provider: "gmail", address: "owner@gmail.example", app_password: "abcd efgh ijkl mnop" } }
    expect(response).to redirect_to(settings_path(anchor: "inbox-#{Inbox.last.id}"))
    post settings_inboxes_path, params: { inbox: { provider: "gmail", address: "work@gmail.example", app_password: "work-secret" } }
    post settings_inboxes_path, params: { inbox: { provider: "fastmail", address: "owner@fastmail.example" } }
    fastmail = Inbox.fastmail.sole
    post test_settings_inbox_path(fastmail), params: { inbox: { app_password: "fm-secret" } }
    expect(flash[:key_test]).to include("outcome" => "connected", "subject" => "fastmail")
    patch settings_llm_path, params: { setting: { anthropic_api_key: "sk-ant-secret", llm_model: "claude-haiku-5-5" } }

    expect(Inbox.gmail.order(:id).pluck(:address)).to eq(%w[owner@gmail.example work@gmail.example])
    expect(Inbox.gmail.first).to have_attributes(app_password: "abcdefghijklmnop", status: "connected")
    expect(fastmail.reload).to be_connected
    expect(Setting.current).to have_attributes(anthropic_api_key: "sk-ant-secret")
    expect(LlmKey.in_use).to be_saved

    get settings_path

    expect(response.body).to include("owner@gmail.example", "work@gmail.example", "owner@fastmail.example")
    expect(response.body).not_to include("abcdefgh", "work-secret", "fm-secret", "sk-ant-secret")
    expect(response.body).to include("Saved. Type a new one to replace it.")
    expect(response.body).not_to include("Finish setting up", "Add an LLM key")
  end

  it "keeps a saved secret when its field is left blank" do
    inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "keep-me")
    Setting.create!(gemini_api_key: "gem-key")

    patch settings_inbox_path(inbox), params: { inbox: { address: "owner@gmail.example", app_password: "" } }
    patch settings_llm_path, params: { setting: { gemini_api_key: "", anthropic_api_key: "", llm_model: "gemini-3.5-flash-lite" } }

    expect(inbox.reload.app_password).to eq("keep-me")
    expect(Setting.current).to have_attributes(gemini_api_key: "gem-key", llm_model: "gemini-3.5-flash-lite")
    expect(LlmKey.in_use).to be_saved
  end

  it "adds an Other IMAP server Inbox with its own server settings, and links each provider's app-password help" do
    get settings_path
    expect(response.body).to include("Yahoo", "AOL", "iCloud", "Zoho", "Proton Mail (Bridge)", "Other IMAP server",
                                     "https://support.apple.com/102654", "Bridge must be running on this Mac")

    post settings_inboxes_path, params: { inbox: { provider: "other", address: "me@work.example", app_password: "pw" } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Host can&#39;t be blank")

    post settings_inboxes_path, params: { inbox: { provider: "other", address: "me@work.example", app_password: "pw",
                                                   host: "mail.work.example", port: "143", security: "starttls",
                                                   login: "me", sent_mailbox: "Sent Items" } }
    inbox = Inbox.other.sole
    expect(inbox).to have_attributes(host: "mail.work.example", port: 143, security: "starttls", login_name: "me",
                                     sent_folder: "Sent Items")

    patch settings_inbox_path(inbox), params: { inbox: { login: "", sent_mailbox: "" } }
    expect(inbox.reload).to have_attributes(login_name: "me@work.example", sent_folder: "Sent")
  end

  it "never changes an Inbox's provider" do
    inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.example")

    patch settings_inbox_path(inbox), params: { inbox: { provider: "fastmail" } }

    expect(inbox.reload).to be_gmail
    expect(inbox.update(provider: :fastmail)).to be(false)
  end

  it "shows a failing Inbox's banner, by address, until a new password is saved" do
    inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "revoked")
    inbox.failing!("[AUTHENTICATIONFAILED] Invalid credentials")
    Setting.current.update!(setup_finished_at: Time.current)

    get root_path
    expect(response.body).to include("owner@gmail.example (Gmail) refused the login", "Invalid credentials",
                                     "#inbox-#{inbox.id}")

    patch settings_inbox_path(inbox), params: { inbox: { app_password: "fresh" } }
    get root_path
    expect(response.body).not_to include("refused the login")
  end

  it "shows a failing LLM key's banner, with the key test's fix text, until Test again passes" do
    LlmKey.new(Setting.create!(anthropic_api_key: "sk-ant-empty", setup_finished_at: Time.current), "anthropic").failing!(:no_credits)

    get root_path
    banner = Nokogiri::HTML(response.body).at_css(".banner-alert")
    expect(banner.text.squish).to eq(
      "Reading mail is paused: the Anthropic key isn't working. " \
      "This key has no credits. Anthropic needs prepaid credit before it answers. Buy the $5 minimum, then Test again. " \
      "Open Billing Emails wait until you save a new key or Test again passes. Fix it in Settings"
    )
    expect(banner.at_css("a[href='https://platform.claude.com/settings/billing']")).to be_present
    expect(banner.at_css("a[href='#{settings_path(anchor: 'llm')}']")).to be_present

    post test_settings_llm_path(provider: "anthropic")
    get root_path
    expect(response.body).not_to include("Reading mail is paused")
  end

  it "marks the Inbox failing when Test connection is refused, and clears it when it succeeds" do
    inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "revoked")
    refusing = FakeImap.new(refuse_login: "[AUTHENTICATIONFAILED] Invalid credentials")
    allow(Imap::Session).to receive(:connect).and_return(refusing, server)

    post test_settings_inbox_path(inbox)
    expect(flash[:key_test]["outcome"]).to start_with("refused")
    expect(inbox.reload).to be_failing

    post test_settings_inbox_path(inbox)
    expect(inbox.reload).to be_connected
  end

  it "tests the connection from the form's button, which sends the form's PATCH as a POST" do
    inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "secret")

    post test_settings_inbox_path(inbox), params: { _method: "post", inbox: { address: "owner@gmail.example" } }

    expect(flash[:key_test]).to include("outcome" => "connected", "subject" => "gmail")
  end

  it "still renders with a failing Inbox whose saved secrets can't be decrypted" do
    Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "revoked").failing!("Invalid credentials")
    Setting.create!(anthropic_api_key: "sk-ant")
    allow_any_instance_of(Inbox).to receive(:app_password).and_raise(ActiveRecord::Encryption::Errors::Decryption)
    allow_any_instance_of(Setting).to receive(:anthropic_api_key).and_raise(ActiveRecord::Encryption::Errors::Decryption)

    get settings_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("refused the login", "Saved. Type a new one to replace it.")
  end

  it "asks for a password before testing, and shows address and provider errors on the form" do
    fastmail = Inbox.create!(provider: :fastmail, address: "owner@fastmail.example")
    post test_settings_inbox_path(fastmail)
    expect(flash[:alert]).to eq("Save an app password for owner@fastmail.example first.")

    post settings_inboxes_path, params: { inbox: { provider: "gmail", address: "Owner@Fastmail.example" } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Address has already been taken")

    post settings_inboxes_path, params: { inbox: { provider: "hotmail", address: "x@hotmail.example" } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(Inbox.count).to eq(1)
  end

  it "removes an Inbox only while no mail has been read from it, and otherwise pauses it" do
    empty = Inbox.create!(provider: :gmail, address: "spare@gmail.example")
    used = Inbox.create!(provider: :fastmail, address: "owner@fastmail.example", app_password: "secret")
    Email.create!(email_attributes(inbox: used))

    get settings_path
    expect(response.body).to include(settings_inbox_path(empty), pause_settings_inbox_path(used))
    expect(response.body).not_to include(resume_settings_inbox_path(used))

    delete settings_inbox_path(empty)
    delete settings_inbox_path(used)
    expect(flash[:alert]).to eq("owner@fastmail.example has mail read from it, so it can only be paused.")
    expect(Inbox.exists?(empty.id)).to be(false)
    expect(used.reload).to be_persisted

    post pause_settings_inbox_path(used)
    expect(used.reload).to be_paused
    expect(Inbox.pollable).to be_empty
    expect(used.emails.count).to eq(1)

    get settings_path
    expect(response.body).to include("Paused", resume_settings_inbox_path(used))
  end

  it "never reports a Paused Inbox as failing, nor syncs it" do
    inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "revoked")
    inbox.failing!("Invalid credentials")
    inbox.pause!
    Setting.current.update!(setup_finished_at: Time.current)

    get root_path
    expect(response.body).not_to include("refused the login")

    post sync_path
    expect(flash[:alert]).to include("No Inbox can be read yet")
  end

  it "shows each Stage's Quiet period and saves an edited one" do
    get settings_path
    expect(response.body).to include("Quiet periods", "Applied", "Screening", "Interviewing", "Offer")
    expect(response.body).to include('value="30"', 'value="10"')

    patch settings_quiet_periods_path, params: { setting: { applied_quiet_days: "45", offer_quiet_days: "7" } }

    expect(response).to redirect_to(settings_path)
    expect(flash[:notice]).to eq("Quiet periods saved.")
    expect(Setting.current).to have_attributes(applied_quiet_days: 45, offer_quiet_days: 7, screening_quiet_days: 14)
  end

  it "refuses a Quiet period that isn't a whole number of days, keeping the others" do
    patch settings_quiet_periods_path, params: { setting: { screening_quiet_days: "0", offer_quiet_days: "7" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("must be greater than 0")
    expect(Setting.current).to have_attributes(screening_quiet_days: 14, offer_quiet_days: 10)
  end

  it "keeps saved LLM keys when Quiet periods are saved" do
    Setting.create!(anthropic_api_key: "sk-ant")

    patch settings_quiet_periods_path, params: { setting: { interviewing_quiet_days: "20", anthropic_api_key: "" } }

    expect(Setting.current).to have_attributes(anthropic_api_key: "sk-ant", interviewing_quiet_days: 20)
  end

  it "warns before the fields where a Gmail or Fastmail account may not be able to connect, more strongly at work or school" do
    personal = Inbox.create!(provider: :gmail, address: "owner@gmail.com")
    work = Inbox.create!(provider: :gmail, address: "owner@work.example")
    gmail = "Work and school Google accounts often block app passwords, and only your admin can change that. " \
            "Accounts that sign in only with a security key, or use Advanced Protection, have no App passwords page " \
            "and need another Inbox."

    get settings_path

    page = Nokogiri::HTML(response.body)
    warning = ->(scope) { page.css("#{scope} .provider-warning").map { _1.text.squish } }
    expect(warning.("#new-inbox")).to eq([ gmail, "Fastmail Basic plans can't read mail over IMAP, so they can't be an Inbox here." ])
    expect(warning.("#inbox-#{personal.id}")).to eq([ gmail ])
    expect(warning.("#inbox-#{work.id}")).to eq([ "This looks like a work or school account. #{gmail}" ])
    expect(page.at_css("#inbox-#{work.id} .provider-warning strong").text).to eq("This looks like a work or school account.")
  end
end
