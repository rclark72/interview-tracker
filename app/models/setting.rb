# The app's single row of settings: one LLM API key per provider, kept encrypted, with its status,
# the model in use, the Quiet period of each Stage past Prospect, and the time zone pages show
# times in. Saved keys are never shown again, only replaced.
#
# The LLM key status (onboarding spec, section 7): like an Inbox, each key is working or failing.
# It is failing once a call fails because of the key, a wrong key or no credits (the key test's
# outcomes of the same names), and working again once a new key is saved or a test passes. Rate
# limits and network errors don't count. Whether the key can search the web is known only from
# its last test: yes, no (billing, a free Gemini key) or unknown.
# When the key in use passes a test, what waited for it catches up (LlmKeyCatchUpJob).
class Setting < ApplicationRecord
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
  KEY_COLUMNS = LLM_PROVIDERS.keys.index_with { |provider| :"#{provider}_api_key" }.freeze
  # Why a provider's key is failing, or nil while it works; and whether it can search.
  KEY_FAILURE_COLUMNS = LLM_PROVIDERS.keys.index_with { |provider| :"#{provider}_key_failure" }.freeze
  KEY_CAN_SEARCH_COLUMNS = LLM_PROVIDERS.keys.index_with { |provider| :"#{provider}_key_can_search" }.freeze
  KEY_FAILURES = LlmClient::Failed::KEY_FAILURES
  # Why a key is failing, in the key test's words (onboarding spec, section 5): the headline of its
  # fix text, also given as the reason a Company profile lookup waits for the key.
  KEY_FAILURE_HEADLINES = { wrong_key: "%<provider>s doesn't recognise this key.", no_credits: "This key has no credits." }.freeze
  CAN_SEARCH = %i[yes no unknown].freeze
  # Days each Stage can go without hearing from the other side before it becomes Ghosted. A
  # Prospect waits on the owner, so it has none.
  QUIET_DAYS_COLUMNS = Stage::CAN_GO_QUIET.index_with { |stage| :"#{stage}_quiet_days" }.freeze

  encrypts(*KEY_COLUMNS.values)
  KEY_COLUMNS.each_value { |column| normalizes column, with: ->(key) { key.strip } }

  # A new key clears what was known about the old one.
  before_save :reset_key_statuses
  # Switching to a key already saved and not failing catches up too; a key typed with the switch
  # waits for its test.
  after_update_commit -> { LlmKeyCatchUpJob.perform_later }, if: :switched_to_working_key?

  validates :llm_model, inclusion: { in: LLM_MODELS.keys }
  validates(*QUIET_DAYS_COLUMNS.values, numericality: { only_integer: true, greater_than: 0 })
  validates :time_zone, inclusion: { in: ActiveSupport::TimeZone.all.map(&:name), message: "is not a known time zone" }

  def self.current
    first || new
  end

  def self.llm_key_failure_headline(provider, failure)
    format(KEY_FAILURE_HEADLINES.fetch(failure.to_sym), provider: LLM_PROVIDERS.fetch(provider))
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

  # Extraction runs only when the model in use has a key; until then Emails wait as unprocessed.
  def llm_ready? = llm_key_saved?

  # While the key in use is failing, extraction is paused: no LLM calls, and Emails wait as
  # unprocessed until a key is saved or a test passes (onboarding spec, section 7).
  def extraction_paused? = llm_key_failing?

  # Whether Emails are extracted now: the key in use is saved and not failing.
  def extraction_runs? = llm_ready? && !extraction_paused?

  # :working or :failing. Read from a plain column, so banners render without decrypting the key.
  def llm_key_status(provider = llm_provider) = llm_key_failure(provider) ? :failing : :working
  def llm_key_failing?(provider = llm_provider) = llm_key_status(provider) == :failing

  # Why the key is failing: :wrong_key or :no_credits, for the key test's fix text. nil while it works.
  def llm_key_failure(provider = llm_provider)
    self[KEY_FAILURE_COLUMNS.fetch(provider)]&.to_sym
  end

  # Whether the key can search the web, so look up Company profiles: :yes, :no or :unknown.
  def llm_key_can_search(provider = llm_provider)
    self[KEY_CAN_SEARCH_COLUMNS.fetch(provider)]&.to_sym || :unknown
  end

  # Known not to search, so Company profile lookups are skipped (onboarding spec, section 7).
  def llm_key_cant_search?(provider = llm_provider) = llm_key_can_search(provider) == :no

  # A call failed because of the key: failure is :wrong_key or :no_credits (LlmClient::Failed#key_failure).
  def llm_key_failing!(provider, failure)
    raise ArgumentError, "#{failure} is not the key's fault" unless KEY_FAILURES.include?(failure&.to_sym)

    update!(KEY_FAILURE_COLUMNS.fetch(provider) => failure.to_s)
  end

  # A call failed (LlmClient::Failed). A wrong key or no credits marks the key failing; a search
  # refused for want of billing marks it unable to search. Only while the key that made the call is
  # still the one saved: a key saved since isn't blamed for the old one's refusal. Returns whether
  # the failure was put down to the key saved; any other failure is not.
  def llm_call_failed!(failure)
    return false unless failure.key_failure || failure.kind == :cant_search

    with_lock do
      next false unless LlmClient::Failed.digest(decryptable_key(KEY_COLUMNS.fetch(failure.provider))) == failure.key_digest

      if failure.key_failure then llm_key_failing!(failure.provider, failure.key_failure)
      elsif failure.kind == :cant_search then llm_key_cant_search!(failure.provider)
      end
      true
    end
  end

  # A call that searched the web was refused for want of billing (LlmClient::Failed kind :cant_search).
  def llm_key_cant_search!(provider)
    update!(KEY_CAN_SEARCH_COLUMNS.fetch(provider) => "no")
  end

  # Records an LlmKeyTest::Result. A key that reads mail is working, and its search outcome says
  # whether it can search (a search that failed for another reason leaves that unknown). A wrong
  # key or no credits is failing. Any other outcome says nothing about the key, so changes nothing.
  # The key in use passing its test catches up on what waited for it (onboarding spec, section 7),
  # once for each test. Saving a key alone doesn't: its test follows, and may find it failing.
  def llm_key_tested!(result)
    provider = result.provider
    case result.outcome
    when :works then update!(KEY_FAILURE_COLUMNS.fetch(provider) => nil, KEY_CAN_SEARCH_COLUMNS.fetch(provider) => "yes")
    when :cant_search then update!(KEY_FAILURE_COLUMNS.fetch(provider) => nil, KEY_CAN_SEARCH_COLUMNS.fetch(provider) => "no")
    when :search_failed then update!(KEY_FAILURE_COLUMNS.fetch(provider) => nil)
    when *KEY_FAILURES then return llm_key_failing!(provider, result.outcome)
    else return
    end
    LlmKeyCatchUpJob.perform_later if provider == llm_provider
  end

  private

  def switched_to_working_key?
    provider_was = LLM_MODELS.dig(llm_model_previously_was, :provider)
    return false unless saved_change_to_llm_model? && provider_was != llm_provider

    extraction_runs? && !saved_change_to_attribute?(KEY_COLUMNS.fetch(llm_provider))
  end

  def reset_key_statuses
    KEY_COLUMNS.each do |provider, column|
      next unless will_save_change_to_attribute?(column)

      self[KEY_FAILURE_COLUMNS.fetch(provider)] = nil
      self[KEY_CAN_SEARCH_COLUMNS.fetch(provider)] = nil
    end
  end

  def decryptable_key(column)
    public_send(column)
  rescue ActiveRecord::Encryption::Errors::Base
    nil
  end
end
