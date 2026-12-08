require "rails_helper"

RSpec.describe "Settings", type: :request do
  let(:server) { FakeImap.new }

  before { allow(Imap::Session).to receive(:connect).and_return(server) }

  it "shows a form for each Inbox and the LLM, with a banner listing what's left to set up" do
    get root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Finish setting up:", "add an Inbox app password",
                                      "add the Anthropic API key for Claude Haiku 5.5")

    get settings_path

    expect(response.body).to include("Gmail", "Fastmail", "Test connection", "Anthropic API key", "Model in use")
  end

  it "sets up both Inboxes and a key from the browser, and never shows a saved secret again" do
    patch settings_inbox_path("gmail"), params: { inbox: { address: "owner@gmail.example", app_password: "abcd efgh ijkl mnop" } }
    expect(response).to redirect_to(settings_path)
    post test_settings_inbox_path("fastmail"), params: { inbox: { address: "owner@fastmail.example", app_password: "fm-secret" } }
    expect(flash[:notice]).to eq("Connected to Fastmail as owner@fastmail.example.")
    patch settings_llm_path, params: { setting: { anthropic_api_key: "sk-ant-secret", llm_model: "claude-haiku-5-5" } }

    expect(Inbox.gmail.sole).to have_attributes(app_password: "abcdefghijklmnop", status: "not_set_up")
    expect(Inbox.fastmail.sole).to be_connected
    expect(Setting.current).to have_attributes(anthropic_api_key: "sk-ant-secret", llm_ready?: true)

    get settings_path

    expect(response.body).not_to include("abcdefgh", "fm-secret", "sk-ant-secret")
    expect(response.body).to include("Saved. Type a new one to replace it.")
    expect(response.body).not_to include("Finish setting up")
  end

  it "keeps a saved secret when its field is left blank" do
    inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "keep-me")
    Setting.create!(gemini_api_key: "gem-key")

    patch settings_inbox_path("gmail"), params: { inbox: { address: "owner@gmail.example", app_password: "" } }
    patch settings_llm_path, params: { setting: { gemini_api_key: "", anthropic_api_key: "", llm_model: "gemini-3.5-flash-lite" } }

    expect(inbox.reload.app_password).to eq("keep-me")
    expect(Setting.current).to have_attributes(gemini_api_key: "gem-key", llm_model: "gemini-3.5-flash-lite", llm_ready?: true)
  end

  it "shows a failing Inbox's banner until a new password is saved" do
    inbox = Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "revoked")
    inbox.failing!("[AUTHENTICATIONFAILED] Invalid credentials")

    get root_path
    expect(response.body).to include("Gmail (owner@gmail.example) refused the login", "Invalid credentials")

    patch settings_inbox_path("gmail"), params: { inbox: { app_password: "fresh" } }
    get root_path
    expect(response.body).not_to include("refused the login")
  end

  it "marks the Inbox failing when Test connection is refused, and clears it when it succeeds" do
    Inbox.create!(provider: :gmail, address: "owner@gmail.example", app_password: "revoked")
    refusing = FakeImap.new(refuse_login: "[AUTHENTICATIONFAILED] Invalid credentials")
    allow(Imap::Session).to receive(:connect).and_return(refusing, server)

    post test_settings_inbox_path("gmail")
    expect(flash[:alert]).to include("refused the login")
    expect(Inbox.gmail.sole).to be_failing

    post test_settings_inbox_path("gmail")
    expect(Inbox.gmail.sole).to be_connected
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

  it "asks for a password before testing, and shows address errors on the form" do
    post test_settings_inbox_path("fastmail"), params: { inbox: { address: "owner@fastmail.example" } }
    expect(flash[:alert]).to eq("Save an app password for Fastmail first.")

    patch settings_inbox_path("gmail"), params: { inbox: { address: "owner@fastmail.example" } }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include("Address has already been taken")

    patch settings_inbox_path("yahoo"), params: { inbox: { address: "x@yahoo.example" } }
    expect(response).to have_http_status(:not_found)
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
end
