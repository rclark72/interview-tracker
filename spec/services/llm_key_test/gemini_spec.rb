require "rails_helper"

# Error fixtures are hand-written from Google's Gemini API docs, since free-tier and empty prepaid
# accounts can't be kept for recording. generateContent answers errors as
# { error: { code, message, status } }: https://ai.google.dev/gemini-api/docs/troubleshooting
# (now https://aistudio.google.com/docs/troubleshooting) and https://aistudio.google.com/docs/api-errors
RSpec.describe LlmKeyTest, "with a Gemini key" do
  url = "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent"
  works = { status: 200 }

  # Each row: what the tiny structured call gets, what the call with a web search gets, the outcome.
  [
    [ "works", works, works, :works ],
    # https://ai.google.dev/gemini-api/docs/troubleshooting: 400 INVALID_ARGUMENT for a key that isn't valid
    [ "a wrong key", { status: 400, error: [ "INVALID_ARGUMENT", "API key not valid. Please pass a valid API key." ] },
      works, :wrong_key ],
    # https://aistudio.google.com/docs/api-errors: 401 authentication, key missing, invalid or expired
    [ "an expired key", { status: 401, error: [ "UNAUTHENTICATED", "API key expired. Please renew the API key." ] },
      works, :wrong_key ],
    # https://aistudio.google.com/docs/api-errors: 402 payment_required, the Prepay balance is empty
    [ "no credits", { status: 402, error: [ "PAYMENT_REQUIRED", "Your prepayment credits are depleted. Add credits to continue." ] },
      works, :no_credits ],
    # https://ai.google.dev/gemini-api/docs/troubleshooting: 429 RESOURCE_EXHAUSTED
    [ "a rate limit", { status: 429, error: [ "RESOURCE_EXHAUSTED", "Resource has been exhausted (e.g. check quota)." ] },
      works, :rate_limited ],
    # https://ai.google.dev/gemini-api/docs/pricing: Grounding with Google Search is not available on
    # the free tier. A free key's search is refused as a 429 against a free-tier quota of 0.
    [ "a free key's search", works, { status: 429, error: [ "RESOURCE_EXHAUSTED", "Quota exceeded for metric: generativelanguage.googleapis.com/search_grounding_free_tier_requests, limit: 0, model: gemini-3.5-flash-lite. Please migrate to a paid tier." ] },
      :cant_search ],
    # https://ai.google.dev/gemini-api/docs/troubleshooting: 403 PERMISSION_DENIED when the project needs billing
    [ "search denied to the project", works, { status: 403, error: [ "PERMISSION_DENIED", "Your project has been denied access. Please contact support." ] },
      :cant_search ],
    [ "a rate limit on the search", works, { status: 429, error: [ "RESOURCE_EXHAUSTED", "Resource has been exhausted (e.g. check quota)." ] },
      :rate_limited ],
    # https://ai.google.dev/gemini-api/docs/troubleshooting: 500 INTERNAL
    [ "a server error on the search", works, { status: 500, error: [ "INTERNAL", "An internal error has occurred." ] },
      :search_failed ]
  ].each do |name, structured, search, outcome|
    it "reports #{outcome} for #{name}" do
      stub_call(url, structured, search: false)
      stub_call(url, search, search: true)

      expect(described_class.call("gemini", setting: gemini_setting)).to have_attributes(provider: "gemini", outcome:)
    end
  end

  [ [ "a timeout", ->(stub) { stub.to_timeout } ], [ "no DNS", ->(stub) { stub.to_raise(SocketError) } ] ].each do |name, fail|
    it "reports no_network for #{name}" do
      fail.call(stub_request(:post, url))

      expect(described_class.call("gemini", setting: gemini_setting).outcome).to eq(:no_network)
    end
  end

  it "sends the saved key on both calls, one with Google Search" do
    stub_call(url, works, search: false)
    stub_call(url, works, search: true)

    described_class.call("gemini", setting: gemini_setting)

    expect(WebMock).to have_requested(:post, url).with(headers: { "x-goog-api-key" => "gem-test" }).twice
  end

  def gemini_setting
    Setting.current.tap { _1.update!(llm_model: "gemini-3.5-flash-lite", gemini_api_key: "gem-test") }
  end

  def search?(request) = Array(JSON.parse(request.body)["tools"]).any? { _1.key?("google_search") }

  def stub_call(url, response, search:)
    body =
      if response[:error]
        status, message = response[:error]
        { error: { code: response[:status], message:, status: } }.to_json
      else
        { candidates: [ { content: { role: "model", parts: [ { text: { ok: true }.to_json } ] }, finishReason: "STOP" } ],
          usageMetadata: { promptTokenCount: 20, candidatesTokenCount: 5, totalTokenCount: 25 } }.to_json
      end
    stub_request(:post, url).with { |request| search?(request) == search }
      .to_return(status: response[:status], headers: { "Content-Type" => "application/json" }, body:)
  end
end
