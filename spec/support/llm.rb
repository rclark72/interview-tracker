# Stubs the LLM provider's HTTP API with WebMock, from answers recorded in spec/fixtures/files/llm.
module LlmSpecHelpers
  ANTHROPIC_URL = "https://api.anthropic.com/v1/messages".freeze
  OPENAI_URL = "https://api.openai.com/v1/responses".freeze
  GEMINI_URL = "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent".freeze
  # Each provider's endpoint, and the model and key its key test specs save.
  KEY_TESTS = {
    "anthropic" => { url: ANTHROPIC_URL, model: "claude-haiku-5-5", key: "sk-ant-spec" },
    "openai" => { url: OPENAI_URL, model: "gpt-6-luna", key: "sk-openai-spec" },
    "gemini" => { url: GEMINI_URL, model: "gemini-3.5-flash-lite", key: "gem-spec" }
  }.freeze

  def llm_setting(model: "claude-haiku-5-5", key: "sk-ant-spec")
    Setting.current.tap { |setting| setting.update!(llm_model: model, anthropic_api_key: key) }
  end

  # A recorded Anthropic response, with placeholders such as __CANDIDATE__ filled in.
  def recorded_answer(name, **placeholders)
    body = file_fixture("llm/#{name}.json").read
    placeholders.each { |key, value| body = body.gsub("__#{key.to_s.upcase}__", value.to_s) }
    body
  end

  def anthropic_body(answer, input_tokens: 900, output_tokens: 120)
    { id: "msg_spec", type: "message", role: "assistant", model: "claude-haiku-5-5",
      content: [ { type: "text", text: answer.is_a?(String) ? answer : answer.to_json } ],
      stop_reason: "end_turn", usage: { input_tokens:, output_tokens: } }.to_json
  end

  def stub_anthropic(body)
    stub_request(:post, ANTHROPIC_URL)
      .to_return(status: 200, headers: { "Content-Type" => "application/json" }, body:)
  end

  # An Anthropic error response, for WebMock's to_return. Hand-written from Anthropic's errors page
  # (https://platform.claude.com/docs/en/api/errors), which names each status and type but quotes
  # no message, so the messages are ours.
  def anthropic_error(status, type, message)
    { status:, headers: { "Content-Type" => "application/json" }, body: { type: "error", error: { type:, message: } }.to_json }
  end

  # https://platform.claude.com/docs/en/api/errors: 401 authentication_error, a wrong key.
  def anthropic_wrong_key = anthropic_error(401, "authentication_error", "invalid x-api-key")

  # https://platform.claude.com/docs/en/api/errors: 402 billing_error, no credits.
  def anthropic_no_credits = anthropic_error(402, "billing_error", "Your credit balance is too low")

  def anthropic_request_body
    request = WebMock::RequestRegistry.instance.requested_signatures.hash.keys
      .reverse.find { |signature| signature.uri.to_s.start_with?("https://api.anthropic.com") }
    JSON.parse(request.body)
  end

  # Saves a key for provider, with its model in use.
  def key_test_setting(provider)
    test = KEY_TESTS.fetch(provider)
    Setting.current.tap { _1.update!(llm_model: test[:model], Setting::KEY_COLUMNS.fetch(provider) => test[:key]) }
  end

  # Stubs one of the key test's two calls: response is { status: } for an answer of { ok: true },
  # or { status:, error: { ... } } with the fields of that provider's error body.
  def stub_key_test_call(provider, response, search:)
    body = response[:error] ? llm_error_body(provider, response[:status], **response[:error]) : llm_ok_body(provider)
    stub_request(:post, KEY_TESTS.fetch(provider)[:url]).with { |request| web_search_request?(provider, request) == search }
      .to_return(status: response[:status], headers: { "Content-Type" => "application/json" }, body:)
  end

  # A 200 answer from provider, for WebMock's to_return: answer is an object for the structured
  # output, or a recorded Anthropic body (a String, recorded_answer) for Anthropic.
  def llm_answer(provider, answer)
    body = provider == "anthropic" && answer.is_a?(String) ? answer : llm_answer_body(provider, answer)
    { status: 200, headers: { "Content-Type" => "application/json" }, body: }
  end

  def web_search_request?(provider, request)
    tools = Array(JSON.parse(request.body)["tools"])
    case provider
    when "anthropic" then tools.any? { _1["type"].to_s.start_with?("web_search") }
    when "openai" then tools.any? { _1["type"] == "web_search" }
    when "gemini" then tools.any? { _1.key?("google_search") }
    end
  end

  private

  # Each provider's error body: https://platform.claude.com/docs/en/api/errors,
  # https://developers.openai.com/api/docs/guides/error-codes, https://ai.google.dev/gemini-api/docs/api-errors
  def llm_error_body(provider, status_code, message:, type: nil, code: nil, status: nil)
    case provider
    when "anthropic" then { type: "error", error: { type:, message: }, request_id: "req_spec" }
    when "openai" then { error: { message:, type:, param: nil, code: } }
    when "gemini" then { error: { code: status_code, message:, status: } }
    end.to_json
  end

  def llm_ok_body(provider) = llm_answer_body(provider, { ok: true })

  # Each provider's plain answer with answer as its structured output: Anthropic's messages
  # (anthropic_body), OpenAI's responses (https://developers.openai.com/api/reference/resources/responses/methods/create)
  # and Gemini's generateContent (https://ai.google.dev/api/generate-content).
  def llm_answer_body(provider, answer)
    case provider
    when "anthropic" then anthropic_body(answer)
    when "openai"
      { id: "resp_spec", object: "response", status: "completed", model: "gpt-6-luna",
        output: [ { type: "message", id: "msg_spec", status: "completed", role: "assistant",
                    content: [ { type: "output_text", text: answer.to_json, annotations: [] } ] } ],
        usage: { input_tokens: 20, output_tokens: 5, total_tokens: 25 } }.to_json
    when "gemini"
      { candidates: [ { content: { role: "model", parts: [ { text: answer.to_json } ] }, finishReason: "STOP" } ],
        usageMetadata: { promptTokenCount: 20, candidatesTokenCount: 5, totalTokenCount: 25 } }.to_json
    end
  end
end

# What every provider's key test spec checks: each row's outcome (what the tiny structured call
# gets, what the call with a web search gets, the outcome), plus works and no network.
RSpec.shared_examples "an LLM key test" do |provider, rows|
  works = { status: 200 }

  [ [ "works", works, works, :works ], *rows ].each do |name, structured, search, outcome|
    it "reports #{outcome} for #{name}" do
      stub_key_test_call(provider, structured, search: false)
      stub_key_test_call(provider, search, search: true)

      expect(described_class.call(provider, setting: key_test_setting(provider))).to have_attributes(provider:, outcome:)
    end
  end

  [ [ "a timeout", ->(stub) { stub.to_timeout } ], [ "no DNS", ->(stub) { stub.to_raise(SocketError) } ] ].each do |name, fail|
    it "reports no_network for #{name}" do
      fail.call(stub_request(:post, LlmSpecHelpers::KEY_TESTS.fetch(provider)[:url]))

      expect(described_class.call(provider, setting: key_test_setting(provider)).outcome).to eq(:no_network)
    end
  end

  it "sends the saved key on both calls, one with a web search" do
    stub_key_test_call(provider, works, search: false)
    stub_key_test_call(provider, works, search: true)

    described_class.call(provider, setting: key_test_setting(provider))

    test = LlmSpecHelpers::KEY_TESTS.fetch(provider)
    expect(WebMock).to have_requested(:post, test[:url]).with { |request| request.headers.values.any? { _1.include?(test[:key]) } }.twice
    expect(WebMock).to have_requested(:post, test[:url]).with { web_search_request?(provider, _1) }.once
  end
end

RSpec.configure { |config| config.include LlmSpecHelpers }
