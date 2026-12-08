class CreateSettings < ActiveRecord::Migration[8.1]
  def change
    # A single row: the LLM keys (Active Record encrypted) and the model in use.
    create_table :settings do |t|
      t.text :anthropic_api_key
      t.text :openai_api_key
      t.text :gemini_api_key
      t.string :llm_model, null: false, default: "claude-haiku-5-5"
      t.timestamps
    end
  end
end
