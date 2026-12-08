# Where each LLM key test result sends the owner to fix it (onboarding spec, section 5): the
# prototype's LLM_HELP deep links (#108), as kept by #113.
module LlmKeyTestsHelper
  LLM_KEY_LINKS = {
    "anthropic" => { keys: [ "Open API keys", "https://platform.claude.com/keys/api-keys" ],
                     billing: [ "Open Billing", "https://platform.claude.com/settings/billing" ] },
    "openai" => { keys: [ "Open API keys", "https://platform.openai.com/api-keys" ],
                  billing: [ "Open Billing", "https://platform.openai.com/account/billing/overview" ] },
    "gemini" => { keys: [ "Open API keys", "https://aistudio.google.com/apikey" ],
                  billing: [ "Set up billing on Google AI Studio", "https://aistudio.google.com/usage" ] }
  }.freeze

  # The key tests just run, by provider, read back from flash (Settings::LlmsController).
  def llm_key_test_results
    Array(flash[:llm_key_tests]).map { LlmKeyTest::Result.new(**_1.symbolize_keys) }.index_by(&:provider)
  end

  def llm_key_test_link(provider, kind)
    text, url = LLM_KEY_LINKS.fetch(provider).fetch(kind)
    link_to text, url, target: "_blank", rel: "noopener"
  end
end
