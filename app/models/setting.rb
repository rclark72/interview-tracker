# The app's single row of settings: one LLM API key per provider, kept encrypted, and the model
# in use. Saved keys are never shown again, only replaced.
class Setting < ApplicationRecord
  LLM_PROVIDERS = { "anthropic" => "Anthropic", "openai" => "OpenAI", "gemini" => "Gemini" }.freeze
  # The candidates from the LLM research. The pick is made with the replay tool.
  LLM_MODELS = {
    "claude-haiku-5-5" => { provider: "anthropic", name: "Claude Haiku 5.5" },
    "gpt-6-luna" => { provider: "openai", name: "GPT-6 Luna" },
    "gemini-3.5-flash-lite" => { provider: "gemini", name: "Gemini 3.5 Flash-Lite" },
    "gemini-3.1-flash-lite" => { provider: "gemini", name: "Gemini 3.1 Flash-Lite" }
  }.freeze
  KEY_COLUMNS = LLM_PROVIDERS.keys.index_with { |provider| :"#{provider}_api_key" }.freeze

  encrypts(*KEY_COLUMNS.values)
  KEY_COLUMNS.each_value { |column| normalizes column, with: ->(key) { key.strip } }

  validates :llm_model, inclusion: { in: LLM_MODELS.keys }

  def self.current
    first || new
  end

  def llm_provider = LLM_MODELS.dig(llm_model, :provider)

  def llm_key(provider = llm_provider)
    public_send(KEY_COLUMNS.fetch(provider))
  end

  # Checks for a saved key without decrypting it, so pages still render if the encryption keys
  # were lost.
  def llm_key_saved?(provider = llm_provider)
    read_attribute_before_type_cast(KEY_COLUMNS.fetch(provider)).present?
  end

  # Extraction runs only when the model in use has a key; until then Emails wait as unprocessed.
  def llm_ready? = llm_key_saved?

  # After the first backfill the owner is asked, once, to skim the Filtered emails' senders. A
  # mailbox's cursor is written when its first scan finishes, so any cursor means a backfill ran.
  def filtered_senders_prompt?
    filtered_senders_prompted_at.nil? && MailboxCursor.exists? && Email.filtered.exists?
  end

  def filtered_senders_prompted!
    self.class.current.tap { _1.update!(filtered_senders_prompted_at: Time.current) unless _1.filtered_senders_prompted_at }
  end
end
