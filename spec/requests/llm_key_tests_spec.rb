require "rails_helper"

# The copy for every LLM key test outcome, word for word from #113 and the prototype it keeps
# (onboarding spec, section 5). The service is stubbed; its own specs cover what each provider says.
RSpec.describe "LLM key tests in Settings", type: :request do
  saved_anyway = "Saved anyway, so you can Test again without pasting it."

  def stub_test(outcome, reason: nil)
    allow(LlmKeyTest).to receive(:call) { |provider, **| LlmKeyTest::Result.new(provider:, outcome:, reason:) }
  end

  def result_box(provider)
    Nokogiri::HTML(response.body).at_css("#llm-test-#{provider}")
  end

  # Each row: provider, outcome, the result's colour, its text and its fix link (text, URL).
  rows = [
    [ "anthropic", :works, "ok", "Works. Reading mail and searching the web for Company profiles both passed.", nil ],
    [ "anthropic", :search_failed, "warn",
      "Works for reading your mail. The web search test failed (web search is not enabled); Company profiles will retry later.", nil ],
    [ "anthropic", :wrong_key, "bad",
      "Anthropic doesn't recognise this key. Check you copied all of it, or create a new one. Open API keys #{saved_anyway}",
      [ "Open API keys", "https://platform.claude.com/keys/api-keys" ] ],
    [ "anthropic", :no_credits, "bad",
      "This key has no credits. Anthropic needs prepaid credit before it answers. Buy the $5 minimum, then Test again. " \
      "Open Billing #{saved_anyway}",
      [ "Open Billing", "https://platform.claude.com/settings/billing" ] ],
    [ "anthropic", :rate_limited, "warn",
      "Anthropic is busy right now. The key looks fine; it hit a rate limit. Test again in a minute. #{saved_anyway}", nil ],
    [ "anthropic", :no_network, "warn",
      "Couldn't reach Anthropic. Check this computer is online, then Test again. #{saved_anyway}", nil ],
    [ "anthropic", :failed, "bad",
      "Anthropic couldn't answer the test (overloaded). Test again in a minute. #{saved_anyway}", nil ],
    # Not in #113: a saved key this computer can no longer decrypt, so nothing was sent.
    [ "anthropic", :key_unreadable, "bad",
      "The saved Anthropic key can't be read. This computer's encryption keys have changed since it was saved. " \
      "Paste the key again, or create a new one. Open API keys",
      [ "Open API keys", "https://platform.claude.com/keys/api-keys" ] ]
  ]

  it "has a row for every outcome" do
    expect(rows.map(&:second).uniq).to match_array(LlmKeyTest::OUTCOMES.keys)
  end

  rows.each do |provider, outcome, colour, text, link|
    it "shows #{provider} #{outcome} with its copy#{' and fix link' if link}" do
      reason = { search_failed: "web search is not enabled", failed: "overloaded" }[outcome]
      stub_test(outcome, reason:)

      patch settings_llm_path, params: { setting: { Setting::KEY_COLUMNS[provider] => "key-#{provider}" } }
      follow_redirect!

      box = result_box(provider)
      expect(box.text.squish).to eq(text)
      expect(box["class"]).to include("key-test-#{colour}")
      if link
        expect(box.at_css("a[href='#{link.last}']").text).to eq(link.first)
      else
        expect(box.css("a")).to be_empty
      end
    end
  end

  it "never words no credits as a rate limit" do
    stub_test(:no_credits)

    patch settings_llm_path, params: { setting: { anthropic_api_key: "sk-ant" } }
    follow_redirect!

    expect(result_box("anthropic").text).not_to match(/rate limit|busy/i)
  end

  it "tests a key straight away when it is saved, and saves it even when it fails" do
    stub_test(:wrong_key)

    patch settings_llm_path, params: { setting: { anthropic_api_key: "sk-ant-wrong" } }

    expect(LlmKeyTest).to have_received(:call).with("anthropic").once
    expect(Setting.current.anthropic_api_key).to eq("sk-ant-wrong")
    expect(response).to redirect_to(settings_path(anchor: "llm"))
  end

  it "tests nothing when no key is typed" do
    stub_test(:works)

    patch settings_llm_path, params: { setting: { anthropic_api_key: "" } }

    expect(LlmKeyTest).not_to have_received(:call)
  end

  it "tests a saved key again from its Test again button" do
    Setting.create!(anthropic_api_key: "sk-ant-saved")
    stub_test(:rate_limited)

    get settings_path
    expect(Nokogiri::HTML(response.body).at_css("button[formaction='#{test_settings_llm_path(provider: "anthropic")}']").text).to eq("Test again")

    post test_settings_llm_path(provider: "anthropic")
    follow_redirect!

    expect(LlmKeyTest).to have_received(:call).with("anthropic").once
    expect(result_box("anthropic").text).to include("Anthropic is busy right now.")
  end

  it "reports a saved key it can't decrypt instead of failing" do
    Setting.create!(anthropic_api_key: "sk-ant-saved")
    allow_any_instance_of(Setting).to receive(:anthropic_api_key).and_raise(ActiveRecord::Encryption::Errors::Decryption)

    post test_settings_llm_path(provider: "anthropic")
    follow_redirect!

    expect(response).to have_http_status(:ok)
    expect(result_box("anthropic").text).to include("The saved Anthropic key can't be read.")
  end

  it "offers no Test again button while no key is saved" do
    get settings_path

    expect(Nokogiri::HTML(response.body).at_css("button[formaction^='#{test_settings_llm_path}']")).to be_nil
  end

  describe "the key's status" do
    it "is failing when the test of a saved key finds a wrong key or no credits" do
      stub_test(:no_credits)

      patch settings_llm_path, params: { setting: { anthropic_api_key: "sk-ant-empty" } }

      expect(LlmKey.in_use).to have_attributes(failing?: true, failure: :no_credits)
    end

    it "is working again, and known to search, when Test again passes" do
      LlmKey.new(Setting.create!(anthropic_api_key: "sk-ant-saved"), "anthropic").failing!(:wrong_key)
      stub_test(:works)

      post test_settings_llm_path(provider: "anthropic")

      expect(LlmKey.in_use).to have_attributes(failing?: false, can_search: :yes)
    end

    it "stays failing when Test again is rate limited" do
      LlmKey.new(Setting.create!(anthropic_api_key: "sk-ant-saved"), "anthropic").failing!(:no_credits)
      stub_test(:rate_limited)

      post test_settings_llm_path(provider: "anthropic")

      expect(LlmKey.in_use.failure).to eq(:no_credits)
    end
  end
end
