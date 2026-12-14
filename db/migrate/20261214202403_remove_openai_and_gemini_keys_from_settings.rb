# Anthropic only, for now (docs/adr/0005-anthropic-only-for-now.md): the OpenAI and Gemini keys and
# their status columns go.
class RemoveOpenaiAndGeminiKeysFromSettings < ActiveRecord::Migration[8.1]
  def change
    %w[openai gemini].each do |provider|
      remove_column :settings, :"#{provider}_api_key", :text
      remove_column :settings, :"#{provider}_key_failure", :string
      remove_column :settings, :"#{provider}_key_can_search", :string
    end
  end
end
