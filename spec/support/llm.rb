# Stubs the LLM provider's HTTP API with WebMock, from answers recorded in spec/fixtures/files/llm.
module LlmSpecHelpers
  ANTHROPIC_URL = "https://api.anthropic.com/v1/messages".freeze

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

  def anthropic_request_body
    request = WebMock::RequestRegistry.instance.requested_signatures.hash.keys
      .reverse.find { |signature| signature.uri.to_s.start_with?("https://api.anthropic.com") }
    JSON.parse(request.body)
  end
end

RSpec.configure { |config| config.include LlmSpecHelpers }
