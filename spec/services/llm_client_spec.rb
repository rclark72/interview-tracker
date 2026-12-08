require "rails_helper"

RSpec.describe LlmClient do
  let(:schema) { Extraction::Schema::SENT_MAIL }
  let(:answer) { { "completed_follow_ups" => [] } }

  it "asks the model in use with its saved key, low reasoning effort and the schema" do
    stub_anthropic(anthropic_body(answer, input_tokens: 640, output_tokens: 18))

    result = described_class.new(setting: llm_setting).call(instructions: "Read this.", input: "An email", schema:)

    expect(result).to have_attributes(provider: "anthropic", model: "claude-haiku-5-5", parsed: answer,
                                      content: answer.to_json, input_tokens: 640, output_tokens: 18)
    expect(result.duration_ms).to be >= 0
    expect(WebMock).to have_requested(:post, LlmSpecHelpers::ANTHROPIC_URL).with(headers: { "x-api-key" => "sk-ant-spec" })
    body = anthropic_request_body
    expect(body).to include("model" => "claude-haiku-5-5")
    expect(body.dig("output_config", "effort")).to eq("low")
    expect(body.dig("output_config", "format", "schema")).to eq(schema["schema"])
    expect(body.to_json).to include("Read this.", "An email")
  end

  it "switches provider with the model in Settings" do
    setting = Setting.current
    setting.update!(llm_model: "gpt-6-luna", openai_api_key: "sk-openai-spec")
    stub_request(:post, "https://api.openai.com/v1/responses").to_return(status: 401, body: "{}")

    expect { described_class.new(setting:).call(instructions: "x", input: "y", schema:) }.to raise_error(described_class::Failed)
    expect(WebMock).to have_requested(:post, "https://api.openai.com/v1/responses")
      .with(headers: { "Authorization" => "Bearer sk-openai-spec" }) { |request| JSON.parse(request.body).dig("reasoning", "effort") == "low" }
  end

  it "refuses to call without a key for the model in use" do
    expect { described_class.new(setting: Setting.current).call(instructions: "x", input: "y", schema:) }
      .to raise_error(described_class::NotSetUp, /Anthropic/)
  end

  it "reports a refused call as failed" do
    stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(status: 401, body: { error: { message: "bad key" } }.to_json)

    expect { described_class.new(setting: llm_setting).call(instructions: "x", input: "y", schema:) }
      .to raise_error(described_class::Failed) { |error| expect(error.duration_ms).to be >= 0 }
  end

  it "keeps an answer that isn't JSON as content only" do
    stub_anthropic(anthropic_body("Sorry, I can't help with that."))

    result = described_class.new(setting: llm_setting).call(instructions: "x", input: "y", schema:)

    expect(result).to have_attributes(content: "Sorry, I can't help with that.", parsed: nil)
  end

  describe "a failed call" do
    def failure_for(response, setting: llm_setting, **call)
      stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_return(status: response[:status], body: response[:body].to_json,
                                                                    headers: { "Content-Type" => "application/json" })
      described_class.new(setting:, max_retries: 0).call(instructions: "x", input: "y", schema:, **call)
    rescue described_class::Failed => failure
      failure
    end

    # https://platform.claude.com/docs/en/api/errors
    def anthropic_error(status, type, message) = { status:, body: { type: "error", error: { type:, message: } } }

    it "says the key is wrong or out of credits, the failures that are the key's fault" do
      wrong_key = failure_for(anthropic_error(401, "authentication_error", "invalid x-api-key"))
      no_credits = failure_for(anthropic_error(402, "billing_error", "Your credit balance is too low"))

      expect(wrong_key).to have_attributes(provider: "anthropic", kind: :wrong_key, key_failure: :wrong_key)
      expect(no_credits).to have_attributes(provider: "anthropic", kind: :no_credits, key_failure: :no_credits)
    end

    it "doesn't blame the key for a rate limit, a server error or no network" do
      rate_limited = failure_for(anthropic_error(429, "rate_limit_error", "Number of request tokens has exceeded your limit"))
      overloaded = failure_for(anthropic_error(529, "overloaded_error", "Overloaded"))
      stub_request(:post, LlmSpecHelpers::ANTHROPIC_URL).to_timeout
      no_network = begin
        described_class.new(setting: llm_setting, max_retries: 0).call(instructions: "x", input: "y", schema:)
      rescue described_class::Failed => failure
        failure
      end

      expect(rate_limited).to have_attributes(kind: :rate_limited, key_failure: nil)
      expect(overloaded).to have_attributes(kind: :failed, key_failure: nil)
      expect(no_network).to have_attributes(kind: :no_network, key_failure: nil)
    end
  end
end
