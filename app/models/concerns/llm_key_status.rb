# What is known about each provider's LLM key in Setting (onboarding spec, section 7). Like an
# Inbox, each key is working or failing. It is failing once a call fails because of the key, a
# wrong key or no credits (the key test's outcomes of the same names), and working again once a
# new key is saved or a test passes. Rate limits and network errors don't count. Whether the key
# can search the web is known from its last test, or a lookup refused for billing: yes, no (a free
# Gemini key) or unknown.
#
# When the key in use passes a test, or the model in use switches to a key that works, what waited
# for it catches up (LlmKeyCatchUpJob).
#
# Kept in plain columns, <provider>_key_failure and <provider>_key_can_search, so banners read
# them without decrypting the key.
module LlmKeyStatus
  extend ActiveSupport::Concern

  # Why a key is failing, in the key test's words (onboarding spec, section 5): the headline of its
  # fix text, also given as the reason a Company profile lookup waits for the key.
  KEY_FAILURE_HEADLINES = { wrong_key: "%<provider>s doesn't recognise this key.", no_credits: "This key has no credits." }.freeze
  # What a test that reads mail says about searching: yes, no, or nothing (left as it was).
  PASSING_TESTS = { works: "yes", cant_search: "no", search_failed: nil }.freeze

  included do
    # A new key clears what was known about the old one.
    before_save :reset_key_statuses
    # Switching to a key already saved and not failing catches up; a key typed with the switch
    # waits for its test.
    after_update_commit -> { LlmKeyCatchUpJob.perform_later }, if: :switched_to_working_key?
  end

  class_methods do
    # Every provider's status columns.
    def key_status_columns = self::LLM_PROVIDERS.keys.flat_map { [ :"#{_1}_key_failure", :"#{_1}_key_can_search" ] }

    def llm_key_failure_headline(provider, failure)
      format(KEY_FAILURE_HEADLINES.fetch(failure.to_sym), provider: self::LLM_PROVIDERS.fetch(provider))
    end
  end

  # :working or :failing.
  def llm_key_status(provider = llm_provider) = llm_key_failure(provider) ? :failing : :working
  def llm_key_failing?(provider = llm_provider) = llm_key_status(provider) == :failing

  # Why the key is failing: :wrong_key or :no_credits, for the key test's fix text. nil while it works.
  def llm_key_failure(provider = llm_provider)
    self[key_status_column(provider, :failure)]&.to_sym
  end

  # Whether the key can search the web, so look up Company profiles: :yes, :no or :unknown.
  def llm_key_can_search(provider = llm_provider)
    self[key_status_column(provider, :can_search)]&.to_sym || :unknown
  end

  # Known not to search, so Company profile lookups are skipped.
  def llm_key_cant_search?(provider = llm_provider) = llm_key_can_search(provider) == :no

  # The key is to blame for a call that failed: failure is :wrong_key or :no_credits.
  def llm_key_failing!(provider, failure)
    raise ArgumentError, "#{failure} is not the key's fault" unless LlmClient::Failed::KEY_FAILURES.include?(failure&.to_sym)

    update!(key_status_column(provider, :failure) => failure.to_s)
  end

  # A call that searched the web was refused for want of billing (LlmClient::Failed kind :cant_search).
  def llm_key_cant_search!(provider)
    update!(key_status_column(provider, :can_search) => "no")
  end

  # A call failed (LlmClient::Failed). A wrong key or no credits marks the key failing; a search
  # refused for want of billing marks it unable to search. Only while the key that made the call is
  # still the one saved: a key saved since isn't blamed for the old one's refusal. Returns whether
  # the failure was put down to the key saved; any other failure is not.
  def llm_call_failed!(failure)
    return false unless failure.key_failure || failure.kind == :cant_search

    with_lock do
      next false unless LlmClient::Failed.digest(decryptable_key(self.class::KEY_COLUMNS.fetch(failure.provider))) == failure.key_digest

      failure.key_failure ? llm_key_failing!(failure.provider, failure.key_failure) : llm_key_cant_search!(failure.provider)
      true
    end
  end

  # Tests the provider's saved key (LlmKeyTest) and records the result (llm_key_tested!), as
  # Settings and the setup checklist both do. Returns the LlmKeyTest::Result.
  def test_llm_key!(provider = llm_provider)
    LlmKeyTest.call(provider).tap { llm_key_tested!(_1) }
  end

  # Records an LlmKeyTest::Result. A key that reads mail is working, and its search outcome says
  # whether it can search (a search that failed for another reason leaves that as it was). A wrong
  # key or no credits is failing. Any other outcome says nothing about the key, so changes nothing.
  # The key in use passing its test catches up on what waited for it, once for each test. Saving a
  # key alone doesn't: its test follows, and may find it failing.
  def llm_key_tested!(result)
    provider = result.provider
    return llm_key_failing!(provider, result.outcome) if LlmClient::Failed::KEY_FAILURES.include?(result.outcome)
    return unless PASSING_TESTS.key?(result.outcome)

    columns = { key_status_column(provider, :failure) => nil }
    columns[key_status_column(provider, :can_search)] = PASSING_TESTS.fetch(result.outcome) if PASSING_TESTS.fetch(result.outcome)
    update!(columns)
    LlmKeyCatchUpJob.perform_later if provider == llm_provider
  end

  private

  def key_status_column(provider, field)
    raise KeyError, "unknown LLM provider #{provider}" unless self.class::LLM_PROVIDERS.key?(provider)

    :"#{provider}_key_#{field}"
  end

  def switched_to_working_key?
    provider_was = self.class::LLM_MODELS.dig(llm_model_previously_was, :provider)
    return false unless saved_change_to_llm_model? && provider_was != llm_provider

    llm_key_works? && !saved_change_to_attribute?(self.class::KEY_COLUMNS.fetch(llm_provider))
  end

  def reset_key_statuses
    self.class::KEY_COLUMNS.each do |provider, column|
      next unless will_save_change_to_attribute?(column)

      self[key_status_column(provider, :failure)] = nil
      self[key_status_column(provider, :can_search)] = nil
    end
  end
end
