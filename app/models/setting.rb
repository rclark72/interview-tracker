# The app's single row of settings: one LLM API key per provider, kept encrypted, with its status
# (read and written through LlmKey), the Apify key, kept encrypted with its status (ApifyKey), the
# model in use, the Quiet period of each Stage past Prospect, and the time zone pages show times
# in. Saved keys are never shown again, only replaced.
class Setting < ApplicationRecord
  include SetupProgress

  LLM_PROVIDERS = { "anthropic" => "Anthropic", "openai" => "OpenAI", "gemini" => "Gemini" }.freeze
  # The candidates from the LLM research. The pick is made with the replay tool, whose cost comes
  # from each one's price: USD per million tokens in and out, standard tier, as researched on
  # 2026-12-08 (issue #2). Claude Haiku 5.5 (prompts up to 100k tokens) and GPT-6 Luna really do
  # cost the same; both were confirmed on the providers' own pages on 2026-12-08. The Gemini ones
  # are unconfirmed: the research's copies of Google's price page disagreed, so recheck them.
  LLM_MODELS = {
    "claude-haiku-5-5" => { provider: "anthropic", name: "Claude Haiku 5.5", price: { input: 0.10, output: 0.50 } },
    "gpt-6-luna" => { provider: "openai", name: "GPT-6 Luna", price: { input: 0.10, output: 0.50 } },
    "gemini-3.5-flash-lite" => { provider: "gemini", name: "Gemini 3.5 Flash-Lite", price: { input: 0.30, output: 2.50 } },
    "gemini-3.1-flash-lite" => { provider: "gemini", name: "Gemini 3.1 Flash-Lite", price: { input: 0.25, output: 1.50 } }
  }.freeze
  # The stronger model of each provider (contact profiles spec, section 7): fixed, with the same key
  # and no setting of its own, for Interviewer briefs and web findings; extraction stays on the model
  # in use. Not one of LLM_MODELS, so it can't be picked. Checked on 2026-12-09 against each
  # provider's model page and ruby_llm 2.2.3's registry (lib/ruby_llm/models.json), which knows all
  # three ids:
  # - claude-sonnet-5-5, $2 / $10: https://platform.claude.com/docs/en/models/sonnet-5-5/overview
  # - gpt-6.2-sol, $2 / $10: https://developers.openai.com/api/docs/models/gpt-6.2-sol
  # - gemini-3.6-flash: https://ai.google.dev/gemini-api/docs/models/gemini-3.6-flash. Google's price
  #   is $0.75 / $3.75 until 2026-12-31 and $1.50 / $7.50 from 2027-01-01
  #   (https://cloud.google.com/gemini-enterprise-agent-platform/generative-ai/pricing); ruby_llm has
  #   the first, the spec's table and this list the lasting one.
  # The ids are those the spec's table names; only Gemini's price differs from it, for this month.
  STRONGER_MODELS = {
    "anthropic" => { id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5", price: { input: 2.00, output: 10.00 } },
    "openai" => { id: "gpt-6.2-sol", name: "GPT-6.2 Sol", price: { input: 2.00, output: 10.00 } },
    "gemini" => { id: "gemini-3.6-flash", name: "Gemini 3.6 Flash", price: { input: 1.50, output: 7.50 } }
  }.freeze
  KEY_COLUMNS = LLM_PROVIDERS.keys.index_with { |provider| :"#{provider}_api_key" }.freeze
  # Every API key column, kept encrypted: the LLM keys and the Apify key.
  API_KEY_COLUMNS = [ *KEY_COLUMNS.values, :apify_api_key ].freeze
  # Days each Stage can go without hearing from the other side before it becomes Ghosted. A
  # Prospect waits on the owner, so it has none.
  QUIET_DAYS_COLUMNS = Stage::CAN_GO_QUIET.index_with { |stage| :"#{stage}_quiet_days" }.freeze

  encrypts(*API_KEY_COLUMNS)
  API_KEY_COLUMNS.each { |column| normalizes column, with: ->(key) { key.strip } }

  # Set while LlmKey#tested! saves a passing test of the key in use, so the save catches up.
  attr_accessor :passed_llm_key_test

  # A new key clears what was known about the old one.
  before_save do
    LLM_PROVIDERS.each_key { LlmKey.new(self, _1).reset_if_replaced }
    ApifyKey.new(self).reset_if_replaced
  end
  # What waited for the key in use catches up once it works again (LlmKey#catch_up_due?).
  after_update_commit :catch_up_llm_key

  validates :llm_model, inclusion: { in: LLM_MODELS.keys }
  validates(*QUIET_DAYS_COLUMNS.values, numericality: { only_integer: true, greater_than: 0 })
  validates :time_zone, inclusion: { in: ActiveSupport::TimeZone.all.map(&:name), message: "is not a known time zone" }

  def self.current
    first || new
  end

  def llm_provider = LLM_MODELS.dig(llm_model, :provider)

  def llm_key(provider = llm_provider)
    public_send(KEY_COLUMNS.fetch(provider))
  end

  # An unsaved copy with another model in use, for one replay run. A key that can't be decrypted,
  # because the encryption keys were lost, counts as not saved.
  def with_model(model)
    self.class.new(llm_model: model, **KEY_COLUMNS.values.index_with { decryptable_key(_1) })
  end

  # How long a Stage's Quiet period lasts, or nil for a Stage that never becomes Ghosted.
  def quiet_period_length(stage)
    column = QUIET_DAYS_COLUMNS[stage.to_s]
    public_send(column).days if column
  end

  # The zone every page shows dates and times in. Stored times stay in UTC.
  def display_time_zone = ActiveSupport::TimeZone[time_zone]

  # A saved key, or nil when it can't be decrypted because the encryption keys were lost.
  def decryptable_key(column)
    public_send(column)
  rescue ActiveRecord::Encryption::Errors::Base
    nil
  end

  private

  def catch_up_llm_key
    due = LlmKey.in_use(self).catch_up_due?
    self.passed_llm_key_test = false
    LlmKeyCatchUpJob.perform_later if due
  end
end
