# Tests one provider's saved LLM key (onboarding spec, section 5): one tiny structured call to the
# model through the extraction path (LlmClient), then one call allowed a single web search, the
# way Company profile lookups search. Each is reported separately, so a key that reads mail but
# can't search still counts as working. Neither call is retried: the owner is waiting.
class LlmKeyTest
  # Every outcome, with its tone: ok works; warn reads mail but can't search, or may pass in a
  # minute; bad needs a fix. Settings shows each in its tone's colour.
  OUTCOMES = {
    works: :ok,
    cant_search: :warn,    # reads mail; the search was refused for billing (a free Gemini key)
    search_failed: :warn,  # reads mail; the search failed for another reason, kept as the reason
    rate_limited: :warn,   # any 429 that isn't no credits
    no_network: :warn,     # the provider couldn't be reached
    wrong_key: :bad,       # the provider doesn't recognise the key
    no_credits: :bad,      # no prepaid credit, on either call. Never reported as a rate limit.
    failed: :bad,          # the structured call failed for any other reason, kept as the reason
    key_unreadable: :bad   # the saved key can't be decrypted, so nothing was sent
  }.freeze

  Result = Data.define(:provider, :outcome, :reason) do
    def initialize(provider:, outcome:, reason: nil)
      outcome = outcome.to_sym
      raise ArgumentError, "unknown LLM key test outcome #{outcome}" unless OUTCOMES.key?(outcome)

      super(provider: provider.to_s, outcome:, reason:)
    end

    def provider_name = Setting::LLM_PROVIDERS.fetch(provider)
    def tone = OUTCOMES.fetch(outcome)
  end

  SCHEMA = Extraction::Schema.object(ok: { type: "boolean" }).freeze
  INSTRUCTIONS = "This is a test of the API key. Answer with ok: true.".freeze
  SEARCH_INSTRUCTIONS = "This is a test of web search. Search the web once for the Wikipedia home page, " \
                        "then answer with ok: true.".freeze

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
  REASON_LENGTH = 160

  def self.call(provider, **options)
    new(**options).call(provider)
  end

  def initialize(setting: Setting.current)
    @setting = setting
  end

  def call(provider)
    client = LlmClient.new(setting: @setting.with_model(model_for(provider)), max_retries: 0)
    failure = attempt { client.call(instructions: INSTRUCTIONS, input: "Key test", schema: SCHEMA) }
    failure ||= attempt(search: true) do
      client.call(instructions: SEARCH_INSTRUCTIONS, input: "Key test", schema: SCHEMA, web_searches: 1)
    end
    failure ? outcome(provider, **failure) : Result.new(provider:, outcome: :works)
  rescue LlmClient::NotSetUp
    # The controller only tests saved keys, so a key that isn't there is one that can't be decrypted.
    Result.new(provider:, outcome: :key_unreadable)
  end

  private

  # The model in use if it is this provider's, else the provider's first.
  def model_for(provider)
    return @setting.llm_model if @setting.llm_provider == provider

    Setting::LLM_MODELS.find { |_, model| model[:provider] == provider }.first
  end

  def attempt(search: false)
    yield
    nil
  rescue LlmClient::Failed => failure
    { error: failure.cause || failure, search: }
  end

  def outcome(provider, error:, search:)
    outcome, reason =
      case error
      when RubyLLM::ConnectionError, Faraday::ConnectionFailed, Faraday::TimeoutError then :no_network
      when RubyLLM::UnauthorizedError then :wrong_key
      else
        if no_credits?(provider, error) then :no_credits
        elsif search && provider == "gemini" && gemini_search_needs_billing?(error) then :cant_search
        elsif error.is_a?(RubyLLM::RateLimitError) then :rate_limited
        else [ search ? :search_failed : :failed, reason(error) ]
        end
      end
    Result.new(provider:, outcome:, reason:)
  end

  def no_credits?(provider, error)
    error.is_a?(RubyLLM::PaymentRequiredError) || NO_CREDIT_CODES.fetch(provider, []).include?(error_code(error))
  end

  def gemini_search_needs_billing?(error)
    GEMINI_BILLING_CODES.include?(error_code(error)) ||
      (error.is_a?(RubyLLM::RateLimitError) && reason(error).match?(GEMINI_FREE_TIER_QUOTA))
  end

  # RubyLLM's errors carry the provider's code; a Faraday error has none.
  def error_code(error) = error.try(:error_code).to_s.downcase

  def reason(error)
    text = error.try(:provider_message).presence
    (text.is_a?(String) ? text : error.message).to_s.squish.truncate(REASON_LENGTH)
  end
end
