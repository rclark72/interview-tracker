require "rails_helper"

# Error fixtures are hand-written, since no-credit accounts can't be kept for recording. Anthropic's
# errors page names each status and type but quotes no message, so messages marked "placeholder"
# are ours, not Anthropic's: https://platform.claude.com/docs/en/api/errors
RSpec.describe LlmKeyTest, "with an Anthropic key" do
  placeholder = "Placeholder, not Anthropic's wording."
  search_off = { status: 400, error: { type: "invalid_request_error", message: "web search is not enabled" } }

  it_behaves_like "an LLM key test", "anthropic", [
    # https://platform.claude.com/docs/en/api/errors: 401 authentication_error
    [ "a wrong key", { status: 401, error: { type: "authentication_error", message: placeholder } }, { status: 200 }, :wrong_key ],
    # https://platform.claude.com/docs/en/api/errors: 402 billing_error
    [ "no credits", { status: 402, error: { type: "billing_error", message: placeholder } }, { status: 200 }, :no_credits ],
    # Not documented: Anthropic's errors page has no 400 for an empty balance. RubyLLM's
    # ErrorMiddleware (PAYMENT_REQUIRED_PATTERNS) reads a 400 saying "credit balance is too low" as
    # payment required; that phrase is the only wording here.
    [ "no credits, told as a 400", { status: 400, error: { type: "invalid_request_error", message: "credit balance is too low" } },
      { status: 200 }, :no_credits ],
    # https://platform.claude.com/docs/en/api/errors: 429 rate_limit_error
    [ "a rate limit", { status: 429, error: { type: "rate_limit_error", message: placeholder } }, { status: 200 }, :rate_limited ],
    # https://platform.claude.com/docs/en/api/errors: 402 billing_error, the same on the search as on
    # the structured call
    [ "no credits on the search", { status: 200 }, { status: 402, error: { type: "billing_error", message: placeholder } },
      :no_credits ],
    # https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-search-tool: with web search
    # turned off in Console, the request fails with a 400 invalid_request_error "that says web search
    # is not enabled". The page doesn't give the exact message; this is its own phrase.
    [ "search turned off", { status: 200 }, search_off, :search_failed ],
    # https://platform.claude.com/docs/en/api/errors: a 400 when usage reaches a spend limit you set.
    # It mentions billing, but only a free Gemini key reads as can't search.
    [ "a 400 that mentions billing on the search", { status: 200 },
      { status: 400, error: { type: "invalid_request_error", message: "#{placeholder} Spend limit reached; check billing." } },
      :search_failed ],
    # https://platform.claude.com/docs/en/api/errors: 429 rate_limit_error, on the search
    [ "a rate limit on the search", { status: 200 }, { status: 429, error: { type: "rate_limit_error", message: placeholder } },
      :rate_limited ]
  ]

  it "keeps the reason a search failed" do
    stub_key_test_call("anthropic", { status: 200 }, search: false)
    stub_key_test_call("anthropic", search_off, search: true)

    expect(described_class.call("anthropic", setting: llm_setting).reason).to eq("web search is not enabled")
  end

  it "makes one structured call and one with a single web search" do
    stub_key_test_call("anthropic", { status: 200 }, search: false)
    stub_key_test_call("anthropic", { status: 200 }, search: true)

    described_class.call("anthropic", setting: llm_setting)

    expect(WebMock).to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL)
      .with { |request| web_search_request?("anthropic", request) && search_tool(request)["max_uses"] == 1 }
    expect(WebMock).to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL)
      .with { |request| !web_search_request?("anthropic", request) && JSON.parse(request.body).dig("output_config", "format", "schema") }
  end

  it "tests a provider's key with its first model when another provider's model is in use" do
    setting = Setting.current
    setting.update!(llm_model: "gpt-6-luna", anthropic_api_key: "sk-ant-test")
    stub_key_test_call("anthropic", { status: 200 }, search: false)
    stub_key_test_call("anthropic", { status: 200 }, search: true)

    expect(described_class.call("anthropic", setting:).outcome).to eq(:works)
    expect(WebMock).to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL)
      .with { |request| JSON.parse(request.body)["model"] == "claude-haiku-5-5" }.twice
  end

  it "reports a saved key it can't decrypt as unreadable, without calling Anthropic" do
    setting = llm_setting
    allow(setting).to receive(:anthropic_api_key).and_raise(ActiveRecord::Encryption::Errors::Decryption)

    expect(described_class.call("anthropic", setting:)).to have_attributes(provider: "anthropic", outcome: :key_unreadable)
    expect(WebMock).not_to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL)
  end

  def search_tool(request)
    Array(JSON.parse(request.body)["tools"]).find { _1["type"].to_s.start_with?("web_search") }
  end
end
