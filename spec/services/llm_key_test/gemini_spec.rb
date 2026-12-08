require "rails_helper"

# Error fixtures are hand-written, since free-tier and empty prepaid accounts can't be kept for
# recording. generateContent answers errors as { error: { code, message, status } }. Statuses are
# the ones each cited page names. Messages marked "placeholder" are ours, not Google's.
RSpec.describe LlmKeyTest, "with a Gemini key" do
  placeholder = "Placeholder, not Google's wording."
  # https://firebase.google.com/docs/ai-logic/error-codes: 429 "Resource exhausted, please try again later."
  rate_limit = { status: 429, error: { status: "RESOURCE_EXHAUSTED", message: "Resource exhausted, please try again later." } }

  it_behaves_like "an LLM key test", "gemini", [
    # https://firebase.google.com/docs/ai-logic/error-codes: 400 "API key not valid. Please pass a valid API key."
    [ "a wrong key", { status: 400, error: { status: "invalid_request", message: "API key not valid. Please pass a valid API key." } },
      { status: 200 }, :wrong_key ],
    # https://ai.google.dev/gemini-api/docs/api-errors: 401 authentication, a key missing, invalid or expired
    [ "an expired key", { status: 401, error: { status: "authentication", message: placeholder } }, { status: 200 }, :wrong_key ],
    # https://ai.google.dev/gemini-api/docs/api-errors: 402 payment_required, the Prepay credit balance is used up
    [ "no credits", { status: 402, error: { status: "payment_required", message: placeholder } }, { status: 200 }, :no_credits ],
    [ "a rate limit", rate_limit, { status: 200 }, :rate_limited ],
    # Not documented: https://aistudio.google.com/docs/pricing says Grounding with Google Search is
    # "Not available" on the free tier, but no page shows how a free key's search is refused. This
    # assumes a 429 against a free-tier quota of 0; the message is a placeholder naming both.
    [ "a free key's search", { status: 200 },
      { status: 429, error: { status: "RESOURCE_EXHAUSTED", message: "#{placeholder} Search grounding free_tier quota, limit: 0." } },
      :cant_search ],
    # https://ai.google.dev/gemini-api/docs/api-errors: 400 failed_precondition, a prerequisite such as
    # billing isn't met
    [ "search with billing off", { status: 200 }, { status: 400, error: { status: "failed_precondition", message: placeholder } },
      :cant_search ],
    # https://ai.google.dev/gemini-api/docs/troubleshooting: 403 PERMISSION_DENIED, "Your project has
    # been denied access", when the project shows Free tier unavailable or Payment needed
    [ "search denied to the project", { status: 200 },
      { status: 403, error: { status: "PERMISSION_DENIED", message: "Your project has been denied access." } }, :cant_search ],
    [ "a rate limit on the search", { status: 200 }, rate_limit, :rate_limited ],
    # https://ai.google.dev/gemini-api/docs/api-errors: 402 payment_required, the same on the search
    [ "no credits on the search", { status: 200 }, { status: 402, error: { status: "payment_required", message: placeholder } },
      :no_credits ],
    # https://ai.google.dev/gemini-api/docs/api-errors: 500 api_error
    [ "a server error on the search", { status: 200 }, { status: 500, error: { status: "api_error", message: placeholder } },
      :search_failed ]
  ]
end
