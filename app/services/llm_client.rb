require "ruby_llm"

# The one place the app talks to an LLM. The provider and model come from Settings at call time,
# with that provider's saved key, so switching model is a Settings change. A client that uses the
# stronger model asks that provider's (Setting::STRONGER_MODELS) instead, on the same key. Reasoning
# effort is low: extraction reads, it doesn't plan. Answers are structured output against a JSON
# Schema.
class LlmClient
  class NotSetUp < StandardError; end

  # A call that failed, with how long it took, the provider it was sent to and what kind of
  # failure it was (Failed.kind_of). The provider's own error is kept as #cause. key_digest tells
  # which key made the call (Failed.digest), so a key saved since isn't blamed for it, without
  # keeping the key itself in an error that may be logged. A refusal because of the key is
  # recorded against the saved key before the failure is raised (LlmKey.refused!); blamed? tells
  # whether it was put down to that key.
  class Failed < StandardError
    # Every kind of failure. A wrong key or no credits are the key's fault (KEY_FAILURES); the
    # owner has to fix the key. The rest may pass on their own.
    KINDS = %i[wrong_key no_credits cant_search rate_limited no_network failed].freeze
    KEY_FAILURES = %i[wrong_key no_credits].freeze

    # Error codes that mean no prepaid credit, besides any 402 (Anthropic billing_error, Gemini
    # payment_required). OpenAI says so as a 429: read error.code, though error.type can still be
    # insufficient_quota. https://developers.openai.com/api/docs/guides/error-codes
    NO_CREDIT_CODES = { "openai" => %w[credit_balance_exhausted insufficient_quota] }.freeze
    # A free Gemini key has no search grounding (https://aistudio.google.com/docs/pricing). Google
    # refuses a project without billing as 400 failed_precondition or 403 PERMISSION_DENIED
    # (https://ai.google.dev/gemini-api/docs/api-errors, .../troubleshooting). How a free key's
    # search is refused isn't documented; a 429 against a free-tier quota of 0 is assumed.
    GEMINI_BILLING_CODES = %w[failed_precondition permission_denied].freeze
    GEMINI_FREE_TIER_QUOTA = /free[_ ]tier|limit: 0\b/i

    attr_reader :duration_ms, :provider, :kind, :key_digest
    attr_writer :blamed

    def blamed? = !!@blamed

    def self.digest(key) = Digest::SHA256.hexdigest(key.to_s)

    # What kind of failure a provider's error is. search: the call was allowed to search the web,
    # so a Gemini billing refusal means the key can't search rather than that it failed.
    def self.kind_of(error, provider:, search: false)
      case error
      when RubyLLM::ConnectionError, Faraday::ConnectionFailed, Faraday::TimeoutError then :no_network
      when RubyLLM::UnauthorizedError then :wrong_key
      else
        if no_credits?(error, provider) then :no_credits
        elsif search && provider == "gemini" && gemini_search_needs_billing?(error) then :cant_search
        elsif error.is_a?(RubyLLM::RateLimitError) then :rate_limited
        else :failed
        end
      end
    end

    def self.no_credits?(error, provider)
      error.is_a?(RubyLLM::PaymentRequiredError) || NO_CREDIT_CODES.fetch(provider, []).include?(error_code(error))
    end

    def self.gemini_search_needs_billing?(error)
      GEMINI_BILLING_CODES.include?(error_code(error)) ||
        (error.is_a?(RubyLLM::RateLimitError) && message_of(error).match?(GEMINI_FREE_TIER_QUOTA))
    end

    # RubyLLM's errors carry the provider's code; a Faraday error has none.
    def self.error_code(error) = error.try(:error_code).to_s.downcase

    # The provider's own message when it gave one, else the error's.
    def self.message_of(error)
      text = error.try(:provider_message).presence
      (text.is_a?(String) ? text : error.message).to_s.squish
    end
    private_class_method :no_credits?, :gemini_search_needs_billing?, :error_code

    def initialize(message, duration_ms:, provider: nil, kind: :failed, key_digest: nil)
      raise ArgumentError, "unknown LLM failure kind #{kind}" unless KINDS.include?(kind)

      super(message)
      @duration_ms = duration_ms
      @provider = provider
      @kind = kind
      @key_digest = key_digest
    end

    # :wrong_key or :no_credits when the key is to blame, else nil.
    def key_failure = (kind if KEY_FAILURES.include?(kind))

    # For a failure put down to the key (blamed?), why the key now refuses the call, in
    # LlmKey#refusal's terms: :failing or :cant_search. nil otherwise.
    def refusal
      return unless blamed?

      kind == :cant_search ? :cant_search : :failing
    end
  end

  Answer = Data.define(:provider, :model, :content, :parsed, :input_tokens, :output_tokens, :duration_ms)

  REQUEST_TIMEOUT = 120
  # An answer is a few hundred tokens; this only bounds a runaway one.
  MAX_OUTPUT_TOKENS = 8_000

  MAX_RETRIES = 2

  # Which model a client asks: the model in use (Settings), or the provider's stronger model
  # (contact profiles spec, section 7).
  MODELS = %i[model_in_use stronger_model].freeze

  # Where each provider takes a cap on the web search, in its own vocabulary: Anthropic on the tool
  # (max_uses), OpenAI on the response (max_tool_calls, which counts every built-in tool, the search
  # the only one given here;
  # https://developers.openai.com/api/reference/cli/resources/responses/methods/create). Gemini's
  # Google Search takes none (https://ai.google.dev/gemini-api/docs/google-search), so it searches
  # as it sees fit, unless the instructions say otherwise.
  SEARCH_CAPS = { "anthropic" => { tool: :max_uses }, "openai" => { response: :max_tool_calls }, "gemini" => {} }.freeze

  # max_retries: how often a rate limit, server error or dropped connection is tried again. The
  # LLM key test asks for none, so it reports what happened at once. uses: one of MODELS.
  def initialize(setting: Setting.current, max_retries: MAX_RETRIES, uses: :model_in_use,
                 clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
    raise ArgumentError, "unknown model #{uses}" unless MODELS.include?(uses)

    @setting = setting
    @max_retries = max_retries
    @uses = uses
    @clock = clock
  end

  def provider = @setting.llm_provider
  def model = @uses == :stronger_model ? Setting::STRONGER_MODELS.fetch(provider) : @setting.llm_model

  # web_searches: lets the model search the web, at most that many times where the provider takes
  # a cap (SEARCH_CAPS).
  def call(instructions:, input:, schema:, web_searches: nil)
    raise NotSetUp, "no #{Setting::LLM_PROVIDERS.fetch(provider)} key is saved" unless LlmKey.in_use(@setting).saved?

    started = @clock.call
    asking = chat.with_instructions(instructions).with_schema(schema)
    asking = searching(asking, web_searches) if web_searches
    message = asking.ask(input)
    duration_ms = elapsed_ms(started)
    Answer.new(provider:, model:, content: message.content.to_s, parsed: parse(message),
               input_tokens: message.tokens&.input, output_tokens: message.tokens&.output, duration_ms:)
  rescue RubyLLM::Error, Faraday::Error => error
    failure = Failed.new("#{error.class}: #{error.message}", duration_ms: started && elapsed_ms(started), provider:,
                         kind: Failed.kind_of(error, provider:, search: web_searches.present?),
                         key_digest: Failed.digest(@setting.llm_key))
    failure.blamed = LlmKey.refused!(failure)
    raise failure
  end

  private

  def searching(asking, limit)
    cap = SEARCH_CAPS.fetch(provider)
    asking = asking.with_provider_tools(web_search: cap[:tool] ? { cap[:tool] => limit } : {})
    cap[:response] ? asking.with_provider_options(cap[:response] => limit) : asking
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
