require "ruby_llm"

# The one place the app talks to an LLM. The provider and model come from Settings at call time,
# with that provider's saved key, so switching model is a Settings change. Reasoning effort is
# low: extraction reads, it doesn't plan. Answers are structured output against a JSON Schema.
class LlmClient
  class NotSetUp < StandardError; end

  # A call that reached the provider but failed, with how long it took.
  class Failed < StandardError
    attr_reader :duration_ms

    def initialize(message, duration_ms:)
      super(message)
      @duration_ms = duration_ms
    end
  end

  Answer = Data.define(:provider, :model, :content, :parsed, :input_tokens, :output_tokens, :duration_ms)

  REQUEST_TIMEOUT = 120
  # An answer is a few hundred tokens; this only bounds a runaway one.
  MAX_OUTPUT_TOKENS = 8_000

  MAX_RETRIES = 2

  # max_retries: how often a rate limit, server error or dropped connection is tried again. The
  # LLM key test asks for none, so it reports what happened at once.
  def initialize(setting: Setting.current, max_retries: MAX_RETRIES, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    @setting = setting
    @max_retries = max_retries
    @clock = clock
  end

  def provider = @setting.llm_provider
  def model = @setting.llm_model

  # web_searches: lets the model search the web, at most that many times where the provider
  # takes a cap (Anthropic); OpenAI and Gemini search as they see fit.
  def call(instructions:, input:, schema:, web_searches: nil)
    raise NotSetUp, "no #{Setting::LLM_PROVIDERS.fetch(provider)} key is saved" unless @setting.llm_ready?

    started = @clock.call
    asking = chat.with_instructions(instructions).with_schema(schema)
    asking = asking.with_provider_tools(**web_search(web_searches)) if web_searches
    message = asking.ask(input)
    duration_ms = elapsed_ms(started)
    Answer.new(provider:, model:, content: message.content.to_s, parsed: parse(message),
               input_tokens: message.tokens&.input, output_tokens: message.tokens&.output, duration_ms:)
  rescue RubyLLM::Error, Faraday::Error => error
    raise Failed.new("#{error.class}: #{error.message}", duration_ms: started && elapsed_ms(started))
  end

  private

  # Provider tool options use each provider's own vocabulary; only Anthropic's takes a cap.
  def web_search(limit)
    { web_search: provider == "anthropic" ? { max_uses: limit } : {} }
  end

  def chat
    context.chat(model:, provider: provider.to_sym).with_thinking(effort: :low).with_max_output_tokens(MAX_OUTPUT_TOKENS)
  end

  def context
    key = @setting.llm_key
    retries = @max_retries
    RubyLLM.context do |config|
      config.public_send(:"#{provider}_api_key=", key)
      config.request_timeout = REQUEST_TIMEOUT
      config.max_retries = retries
    end
  end

  # Unparseable JSON is kept as nil; the raw content is stored either way.
  def parse(message)
    message.parsed
  rescue JSON::ParserError
    nil
  end

  def elapsed_ms(started)
    ((@clock.call - started) * 1000).round
  end
end
