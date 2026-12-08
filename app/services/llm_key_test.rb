# Tests one provider's saved LLM key (onboarding spec, section 5): one tiny structured call to the
# model through the extraction path (LlmClient), then one call allowed a single web search, the
# way Company profile lookups search. Each is reported separately, so a key that reads mail but
# can't search still counts as working. Neither call is retried: the owner is waiting.
#
# Outcomes:
#   works          both calls answered
#   cant_search    reads mail; the search was refused for billing (a free Gemini key)
#   search_failed  reads mail; the search failed for another reason, kept as the reason
#   wrong_key      the provider doesn't recognise the key
#   no_credits     the account has no prepaid credit: Anthropic 402 billing_error, OpenAI 429
#                  credit_balance_exhausted, Gemini 402. Never reported as a rate limit.
#   rate_limited   any other 429
#   no_network     the provider couldn't be reached
#   failed         the structured call failed for any other reason, kept as the reason
class LlmKeyTest
  Result = Data.define(:provider, :outcome, :reason) do
    def provider_name = Setting::LLM_PROVIDERS.fetch(provider)
    def works? = outcome == :works
  end

  OUTCOMES = %i[works cant_search search_failed wrong_key no_credits rate_limited no_network failed].freeze

  SCHEMA = Extraction::Schema.object(ok: { type: "boolean" }).freeze
  INSTRUCTIONS = "This is a test of the API key. Answer with ok: true.".freeze
  SEARCH_INSTRUCTIONS = "This is a test of web search. Search the web once for the Wikipedia home page, " \
                        "then answer with ok: true.".freeze

  # OpenAI tells an empty prepaid balance as a 429, like a rate limit.
  NO_CREDIT_CODES = %w[billing_error credit_balance_exhausted payment_required].freeze
  # Gemini's free tier has no search grounding. It refuses as a 429 against a free-tier quota of
  # 0, or as a project that needs billing. https://ai.google.dev/gemini-api/docs/pricing
  SEARCH_NEEDS_BILLING = /free[_ ]tier|limit: 0\b|billing/i
  REASON_LENGTH = 160

  def self.call(provider, **options)
    new(**options).call(provider)
  end

  def initialize(setting: Setting.current)
    @setting = setting
  end

  def call(provider)
    client = LlmClient.new(setting: setting_for(provider), max_retries: 0)
    failure = attempt { client.call(instructions: INSTRUCTIONS, input: "Key test", schema: SCHEMA) }
    return result(provider, *structured_outcome(failure)) if failure

    failure = attempt { client.call(instructions: SEARCH_INSTRUCTIONS, input: "Key test", schema: SCHEMA, web_searches: 1) }
    failure ? result(provider, *search_outcome(provider, failure)) : result(provider, :works)
  end

  private

  # An unsaved copy with this provider's key and model: the model in use if it is this
  # provider's, else the provider's first.
  def setting_for(provider)
    model = @setting.llm_provider == provider ? @setting.llm_model : Setting::LLM_MODELS.find { _2[:provider] == provider }.first
    column = Setting::KEY_COLUMNS.fetch(provider)
    Setting.new(llm_model: model, column => @setting.public_send(column))
  end

  def attempt
    yield
    nil
  rescue LlmClient::Failed => failure
    failure.cause || failure
  end

  def structured_outcome(error)
    case error
    when RubyLLM::ConnectionError, Faraday::ConnectionFailed, Faraday::TimeoutError then [ :no_network ]
    when RubyLLM::UnauthorizedError then [ :wrong_key ]
    else
      if no_credits?(error) then [ :no_credits ]
      elsif error.is_a?(RubyLLM::RateLimitError) then [ :rate_limited ]
      else [ :failed, reason(error) ]
      end
    end
  end

  def search_outcome(provider, error)
    outcome, = structured_outcome(error)
    case outcome
    when :no_credits then [ :cant_search ]
    when :rate_limited then search_needs_billing?(provider, error) ? [ :cant_search ] : [ :rate_limited ]
    when :failed then search_needs_billing?(provider, error) ? [ :cant_search ] : [ :search_failed, reason(error) ]
    else [ outcome ]
    end
  end

  def no_credits?(error)
    error.is_a?(RubyLLM::PaymentRequiredError) ||
      (error.respond_to?(:error_code) && NO_CREDIT_CODES.include?(error.error_code.to_s.downcase))
  end

  # Gemini also refuses a project that needs billing as 403 PERMISSION_DENIED or 400
  # FAILED_PRECONDITION. https://ai.google.dev/gemini-api/docs/troubleshooting
  def search_needs_billing?(provider, error)
    return true if reason(error).match?(SEARCH_NEEDS_BILLING)

    provider == "gemini" && (error.is_a?(RubyLLM::ForbiddenError) ||
      (error.respond_to?(:error_code) && error.error_code.to_s.casecmp?("FAILED_PRECONDITION")))
  end

  def reason(error)
    text = error.respond_to?(:provider_message) && error.provider_message.presence
    (text.is_a?(String) ? text : error.message).to_s.squish.truncate(REASON_LENGTH)
  end

  def result(provider, outcome, reason = nil) = Result.new(provider:, outcome:, reason:)
end
