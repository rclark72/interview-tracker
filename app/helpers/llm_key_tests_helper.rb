# Where each LLM key test result sends the owner to fix it (onboarding spec, section 5). The
# links are the prototype's LLM_HELP deep links (#108), checked in the key research
# (docs/research/onboarding-keys.md on claude/project-thread-aqmnwy) and kept by #113.
module LlmKeyTestsHelper
  LLM_KEY_LINKS = {
    "anthropic" => { keys: "https://platform.claude.com/keys/api-keys",
                     billing: [ "Open Billing", "https://platform.claude.com/settings/billing" ] },
    "openai" => { keys: "https://platform.openai.com/api-keys",
                  billing: [ "Open Billing", "https://platform.openai.com/account/billing/overview" ] },
    "gemini" => { keys: "https://aistudio.google.com/apikey",
                  billing: [ "Set up billing on Google AI Studio", "https://aistudio.google.com/usage" ] }
  }.freeze

  # green works; amber reads mail but can't search, or may pass in a minute; pink needs a fix.
  LLM_KEY_TEST_COLOURS = {
    "works" => "ok", "cant_search" => "warn", "search_failed" => "warn", "rate_limited" => "warn",
    "no_network" => "warn", "wrong_key" => "bad", "no_credits" => "bad", "failed" => "bad"
  }.freeze

  def llm_key_test_link(provider, kind)
    text, url = kind == :keys ? [ "Open API keys", LLM_KEY_LINKS.dig(provider, :keys) ] : LLM_KEY_LINKS.dig(provider, :billing)
    link_to text, url, target: "_blank", rel: "noopener"
  end
end
