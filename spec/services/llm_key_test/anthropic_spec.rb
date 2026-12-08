require "rails_helper"

# Error fixtures are hand-written from Anthropic's error docs, since no-credit accounts can't be
# kept for recording: https://platform.claude.com/docs/en/api/errors
RSpec.describe LlmKeyTest, "with an Anthropic key" do
  def error_body(type, message)
    { type: "error", error: { type:, message: }, request_id: "req_spec" }.to_json
  end

  works = { status: 200 }

  # Each row: what the tiny structured call gets, what the call with a web search gets, the outcome.
  [
    [ "works", works, works, :works ],
    # https://platform.claude.com/docs/en/api/errors: 401 authentication_error
    [ "a wrong key", { status: 401, error: [ "authentication_error", "invalid x-api-key" ] }, works, :wrong_key ],
    # https://platform.claude.com/docs/en/api/errors: 402 billing_error
    [ "no credits", { status: 402, error: [ "billing_error", "Your credit balance is too low to access the Anthropic API." ] },
      works, :no_credits ],
    # Not on the errors page, but some accounts are told no credits as a 400 invalid_request_error.
    [ "no credits, told as a 400", { status: 400, error: [ "invalid_request_error", "Your credit balance is too low to access the Anthropic API. Please go to Plans & Billing to upgrade or purchase credits." ] },
      works, :no_credits ],
    # https://platform.claude.com/docs/en/api/errors: 429 rate_limit_error
    [ "a rate limit", { status: 429, error: [ "rate_limit_error", "Number of request tokens has exceeded your per-minute rate limit" ] },
      works, :rate_limited ],
    # https://platform.claude.com/docs/en/api/errors: 402 billing_error, on the search only
    [ "search refused for billing", works, { status: 402, error: [ "billing_error", "Web search requires billing on this organization." ] },
      :cant_search ],
    # https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-search-tool: an admin can turn web
    # search off in Console; the request is then refused as a 400 invalid_request_error.
    [ "search turned off", works, { status: 400, error: [ "invalid_request_error", "web search is not enabled for this organization" ] },
      :search_failed ],
    [ "a rate limit on the search", works, { status: 429, error: [ "rate_limit_error", "Number of web searches has exceeded your rate limit" ] },
      :rate_limited ]
  ].each do |name, structured, search, outcome|
    it "reports #{outcome} for #{name}" do
      stub_call(structured, search: false)
      stub_call(search, search: true)

      result = described_class.call("anthropic", setting: llm_setting)

      expect(result).to have_attributes(provider: "anthropic", outcome:)
    end
  end

  it "keeps the reason a search failed" do
    stub_call(works, search: false)
    stub_call({ status: 400, error: [ "invalid_request_error", "web search is not enabled for this organization" ] }, search: true)

    expect(described_class.call("anthropic", setting: llm_setting).reason).to include("web search is not enabled")
  end

  [ [ "a timeout", ->(stub) { stub.to_timeout } ], [ "no DNS", ->(stub) { stub.to_raise(SocketError) } ] ].each do |name, fail|
    it "reports no_network for #{name}" do
      fail.call(stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL))

      expect(described_class.call("anthropic", setting: llm_setting).outcome).to eq(:no_network)
    end
  end

  it "makes one structured call with the model in use and one with a single web search, with the saved key" do
    stub_call(works, search: false)
    stub_call(works, search: true)

    described_class.call("anthropic", setting: llm_setting(key: "sk-ant-test"))

    expect(WebMock).to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL).twice
    expect(WebMock).to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL)
      .with(headers: { "x-api-key" => "sk-ant-test" }) { |request| search?(request) && search_tool(request)["max_uses"] == 1 }
    expect(WebMock).to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL)
      .with { |request| !search?(request) && JSON.parse(request.body).dig("output_config", "format", "schema") }
  end

  it "tests a provider's key with its first model when another provider's model is in use" do
    setting = Setting.current
    setting.update!(llm_model: "gpt-6-luna", anthropic_api_key: "sk-ant-test")
    stub_call(works, search: false)
    stub_call(works, search: true)

    expect(described_class.call("anthropic", setting:).outcome).to eq(:works)
    expect(WebMock).to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL)
      .with { |request| JSON.parse(request.body)["model"] == "claude-haiku-5-5" }.twice
  end

  def search?(request) = search_tool(request).present?

  def search_tool(request)
    Array(JSON.parse(request.body)["tools"]).find { _1["type"].to_s.start_with?("web_search") }
  end

  def stub_call(response, search:)
    body = response[:error] ? error_body(*response[:error]) : anthropic_body({ ok: true })
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL)
      .with { |request| search?(request) == search }
      .to_return(status: response[:status], headers: { "Content-Type" => "application/json" }, body:)
  end
end
