require "rails_helper"

# Error fixtures are hand-written from OpenAI's error docs, since no-credit accounts can't be kept
# for recording: https://developers.openai.com/api/docs/guides/error-codes. Messages marked
# "placeholder" are ours, not OpenAI's.
RSpec.describe LlmKeyTest, "with an OpenAI key" do
  placeholder = "Placeholder, not OpenAI's wording."
  # https://developers.openai.com/api/docs/guides/error-codes: 429 credit_balance_exhausted, "Your
  # organization has no prepaid credits remaining." Read error.code; error.type can still be
  # insufficient_quota.
  exhausted = { status: 429, error: { type: "insufficient_quota", code: "credit_balance_exhausted",
                                      message: "Your organization has no prepaid credits remaining." } }
  # Not documented: the same page only says error.type can still be insufficient_quota. This is a
  # 429 carrying that type and no code, which RubyLLM reads as the error code insufficient_quota.
  insufficient_quota = { status: 429, error: { type: "insufficient_quota", message: placeholder } }

  it_behaves_like "an LLM key test", "openai", [
    # https://developers.openai.com/api/docs/guides/error-codes: 401 "Incorrect API key provided"
    [ "a wrong key", { status: 401, error: { message: "Incorrect API key provided" } }, { status: 200 }, :wrong_key ],
    [ "no credits", exhausted, { status: 200 }, :no_credits ],
    [ "no credits, coded insufficient_quota", insufficient_quota, { status: 200 }, :no_credits ],
    # https://developers.openai.com/api/docs/guides/error-codes: 429 "Rate limit reached for requests"
    [ "a rate limit", { status: 429, error: { message: "Rate limit reached for requests" } }, { status: 200 }, :rate_limited ],
    [ "no credits on the search", { status: 200 }, exhausted, :no_credits ],
    [ "no credits, coded insufficient_quota, on the search", { status: 200 }, insufficient_quota, :no_credits ],
    # https://developers.openai.com/api/docs/guides/error-codes: 429 "Rate limit reached for requests", on the search
    [ "a rate limit on the search", { status: 200 }, { status: 429, error: { message: "Rate limit reached for requests" } },
      :rate_limited ],
    # Not documented: the error codes page lists no 400 for a refused web search. A 400
    # invalid_request_error with a placeholder message.
    [ "search refused", { status: 200 }, { status: 400, error: { type: "invalid_request_error", message: placeholder } },
      :search_failed ]
  ]
end
