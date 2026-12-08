# The LLM key status (onboarding spec, section 7): each provider's key is working or failing, like
# an Inbox. key_failure says why it is failing (wrong_key or no_credits), so the fix text matches
# the key test's; it is null while the key works. key_can_search is what the last key test found
# about web search: yes, no (billing, a free Gemini key) or null for not known yet.
class LlmKeyStatus < ActiveRecord::Migration[8.1]
  def change
    change_table :settings, bulk: true do |t|
      %w[anthropic openai gemini].each do |provider|
        t.string :"#{provider}_key_failure"
        t.string :"#{provider}_key_can_search"
      end
    end
  end
end
