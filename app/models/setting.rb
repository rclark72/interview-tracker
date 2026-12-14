# The app's single row of settings: the LLM API key (Anthropic's), kept encrypted, with its status
# (read and written through LlmKey), the Apify key, kept encrypted with its status (ApifyKey), the
# model in use, the Quiet period of each Stage past Prospect, and the time zone pages show times
# in. Saved keys are never shown again, only replaced.
class Setting < ApplicationRecord
  include SetupProgress

  # Anthropic only, for now (docs/adr/0005-anthropic-only-for-now.md). Still keyed by provider, so
  # another can come back by adding entries.
  LLM_PROVIDERS = { "anthropic" => "Anthropic" }.freeze
  # The model in use, with its price for the replay tool's cost: USD per million tokens in and out,
  # standard tier (prompts up to 100k tokens), confirmed on Anthropic's pages on 2026-12-08 (issue #2).
  LLM_MODELS = {
    "claude-haiku-5-5" => { provider: "anthropic", name: "Claude Haiku 5.5", price: { input: 0.10, output: 0.50 } }
  }.freeze
  # The stronger model of each provider (contact profiles spec, section 7): fixed, with the same key
  # and no setting of its own, for Interviewer briefs and web findings; extraction stays on the model
  # in use. Not one of LLM_MODELS, so it can't be picked. Only the id: nothing shows its name or
  # prices it, while the spec's table keeps the price. Checked on 2026-12-09 against Anthropic's model
  # page and ruby_llm 2.2.3's registry (lib/ruby_llm/models.json):
  # - claude-sonnet-5-5, $2 / $10: https://platform.claude.com/docs/en/models/sonnet-5-5/overview
  STRONGER_MODELS = { "anthropic" => "claude-sonnet-5-5" }.freeze
  KEY_COLUMNS = LLM_PROVIDERS.keys.index_with { |provider| :"#{provider}_api_key" }.freeze
  # Every API key column, kept encrypted: the LLM keys and the Apify key.
  API_KEY_COLUMNS = [ *KEY_COLUMNS.values, :apify_api_key ].freeze
  # Days each Stage can go without hearing from the other side before it becomes Ghosted. A
  # Prospect waits on the owner, so it has none.
  QUIET_DAYS_COLUMNS = Stage::CAN_GO_QUIET.index_with { |stage| :"#{stage}_quiet_days" }.freeze

  encrypts(*API_KEY_COLUMNS)
  API_KEY_COLUMNS.each { |column| normalizes column, with: ->(key) { key.strip } }

  # A new key clears what was known about the old one.
  before_save do
    LLM_PROVIDERS.each_key { LlmKey.new(self, _1).reset_if_replaced }
    ApifyKey.new(self).reset_if_replaced
  end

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
end
