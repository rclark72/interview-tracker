require "rails_helper"

# Error fixtures are hand-written from OpenAI's error docs, since no-credit accounts can't be kept
# for recording: https://developers.openai.com/api/docs/guides/error-codes
RSpec.describe LlmKeyTest, "with an OpenAI key" do
  url = "https://api.openai.com/v1/responses"
  works = { status: 200 }

  # Each row: what the tiny structured call gets, what the call with a web search gets, the outcome.
  [
    [ "works", works, works, :works ],
    # https://developers.openai.com/api/docs/guides/error-codes: 401 "Incorrect API key provided"
    [ "a wrong key", { status: 401, error: [ "invalid_request_error", "invalid_api_key", "Incorrect API key provided: sk-wrong. You can find your API key at https://platform.openai.com/account/api-keys." ] },
      works, :wrong_key ],
    # https://developers.openai.com/api/docs/guides/error-codes: 429 credit_balance_exhausted, whose
    # type can still be insufficient_quota. It looks like a rate limit, but it is billing.
    [ "no credits", { status: 429, error: [ "insufficient_quota", "credit_balance_exhausted", "Your organization has no prepaid credits remaining. Add credits in your billing settings." ] },
      works, :no_credits ],
    # https://developers.openai.com/api/docs/guides/error-codes: 429 "Rate limit reached for requests"
    [ "a rate limit", { status: 429, error: [ "requests", "rate_limit_exceeded", "Rate limit reached for gpt-6-luna in organization org-spec on requests per min (RPM): Limit 500, Used 500, Requested 1." ] },
      works, :rate_limited ],
    [ "search refused for billing", works, { status: 429, error: [ "insufficient_quota", "credit_balance_exhausted", "Your organization has no prepaid credits remaining. Add credits in your billing settings." ] },
      :cant_search ],
    # https://developers.openai.com/api/docs/guides/error-codes: a 400 for a request the model can't take
    [ "search not supported", works, { status: 400, error: [ "invalid_request_error", nil, "Tool 'web_search' is not supported with this model." ] },
      :search_failed ]
  ].each do |name, structured, search, outcome|
    it "reports #{outcome} for #{name}" do
      stub_call(url, structured, search: false)
      stub_call(url, search, search: true)

      expect(described_class.call("openai", setting: openai_setting)).to have_attributes(provider: "openai", outcome:)
    end
  end

  [ [ "a timeout", ->(stub) { stub.to_timeout } ], [ "no DNS", ->(stub) { stub.to_raise(SocketError) } ] ].each do |name, fail|
    it "reports no_network for #{name}" do
      fail.call(stub_request(:post, url))

      expect(described_class.call("openai", setting: openai_setting).outcome).to eq(:no_network)
    end
  end

  it "sends the saved key on both calls, one with a web search" do
    stub_call(url, works, search: false)
    stub_call(url, works, search: true)

    described_class.call("openai", setting: openai_setting)

    expect(WebMock).to have_requested(:post, url).with(headers: { "Authorization" => "Bearer sk-openai-test" }).twice
  end

  def openai_setting
    Setting.current.tap { _1.update!(llm_model: "gpt-6-luna", openai_api_key: "sk-openai-test") }
  end

  def search?(request) = Array(JSON.parse(request.body)["tools"]).any? { _1["type"] == "web_search" }

  def stub_call(url, response, search:)
    body =
      if response[:error]
        type, code, message = response[:error]
        { error: { message:, type:, param: nil, code: } }.to_json
      else
        { id: "resp_spec", object: "response", status: "completed", model: "gpt-6-luna",
          output: [ { type: "message", id: "msg_spec", status: "completed", role: "assistant",
                      content: [ { type: "output_text", text: { ok: true }.to_json, annotations: [] } ] } ],
          usage: { input_tokens: 20, output_tokens: 5, total_tokens: 25 } }.to_json
      end
    stub_request(:post, url).with { |request| search?(request) == search }
      .to_return(status: response[:status], headers: { "Content-Type" => "application/json" }, body:)
  end
end
