# One provider's LLM key (Glossary: LLM key), read from Setting (onboarding spec, section 7). Like
# an Inbox it is working or failing: failing once a call is refused because of the key, a wrong key
# or no credits (the key test's outcomes of the same names), and working again once a new key is
# saved or a test passes. Rate limits and network errors don't count. Whether it can search the
# web is known from its last test, or a lookup refused for billing: yes, no (a free Gemini key) or
# unknown.
#
# Callers ask by purpose (refusal, allows?) rather than reading the status: extraction needs a
# saved key that isn't failing; a Company profile lookup also needs one not known to be unable to
# search. A refused call is recorded here (refused!, from LlmClient), and only blames the key
# that made it, so a key saved since isn't blamed for the old one's refusal.
#
# When the key in use passes a test, or the model in use switches to a provider whose saved key
# works, what waited for it catches up (catch_up_due?, LlmKeyCatchUpJob).
#
# Kept in plain Setting columns, <provider>_key_failure and <provider>_key_can_search, so banners
# read them without decrypting the key.
class LlmKey
  # Why a key is failing, in the key test's words (onboarding spec, section 5): the headline of its
  # fix text, also given as the reason a Company profile lookup waits for the key.
  FAILURE_HEADLINES = { wrong_key: "%<provider>s doesn't recognise this key.", no_credits: "This key has no credits." }.freeze
  # What a test that reads mail says about searching: yes, no, or nothing (left as it was).
  PASSING_TESTS = { works: "yes", cant_search: "no", search_failed: nil }.freeze
  # What each purpose needs of the key, as the reasons it can be refused, checked in this order.
  PURPOSES = { extraction: %i[not_saved failing], lookup: %i[not_saved failing cant_search] }.freeze

  attr_reader :setting, :provider

  # The key of the model in use.
  def self.in_use(setting = Setting.current) = new(setting)

  def self.status_columns = Setting::LLM_PROVIDERS.keys.flat_map { [ :"#{_1}_key_failure", :"#{_1}_key_can_search" ] }

  def self.failure_headline(provider, failure)
    format(FAILURE_HEADLINES.fetch(failure.to_sym), provider: Setting::LLM_PROVIDERS.fetch(provider))
  end

  # Records a call refused because of the key (LlmClient::Failed): a wrong key or no credits marks
  # the key failing; a search refused for want of billing marks it unable to search. Only while
  # the key that made the call is still the one saved. Returns whether the key was blamed.
  def self.refused!(failure, setting: Setting.current)
    return false unless failure.provider && (failure.key_failure || failure.kind == :cant_search)
    return false unless setting.persisted?

    new(setting, failure.provider).refused!(failure)
  end

  def initialize(setting, provider = setting.llm_provider)
    raise KeyError, "unknown LLM provider #{provider}" unless Setting::LLM_PROVIDERS.key?(provider)

    @setting = setting
    @provider = provider
  end

  def name = Setting::LLM_PROVIDERS.fetch(provider)
  def in_use? = provider == setting.llm_provider

  # Checks for a saved key without decrypting it, so pages still render if the encryption keys
  # were lost.
  def saved? = setting.read_attribute_before_type_cast(Setting::KEY_COLUMNS.fetch(provider)).present?

  # Why the key is failing: :wrong_key or :no_credits. nil while it works.
  def failure = setting[column(:failure)]&.to_sym
  def failing? = !failure.nil?
  def failure_headline = (self.class.failure_headline(provider, failure) if failing?)

  # Saved and not failing.
  def works? = saved? && !failing?

  # Whether it can search the web, so look up Company profiles: :yes, :no or :unknown.
  def can_search = setting[column(:can_search)]&.to_sym || :unknown
  # Known to search: what was skipped because it couldn't catches up (LlmKeyCatchUpJob).
  def searches? = can_search == :yes

  # Why the key can't be used for purpose (PURPOSES): :not_saved, :failing or :cant_search. nil
  # when it can.
  def refusal(purpose)
    PURPOSES.fetch(purpose).find do |reason|
      case reason
      when :not_saved then !saved?
      when :failing then failing?
      when :cant_search then can_search == :no
      end
    end
  end

  def allows?(purpose) = refusal(purpose).nil?

  # The key is to blame for a call that failed: failure is :wrong_key or :no_credits.
  def failing!(failure)
    raise ArgumentError, "#{failure} is not the key's fault" unless LlmClient::Failed::KEY_FAILURES.include?(failure&.to_sym)

    setting.update!(column(:failure) => failure.to_s)
  end

  # A search was refused for want of billing (LlmClient::Failed kind :cant_search).
  def cant_search!
    setting.update!(column(:can_search) => "no")
  end

  # See LlmKey.refused!.
  def refused!(failure)
    setting.with_lock do
      next false unless LlmClient::Failed.digest(setting.decryptable_key(Setting::KEY_COLUMNS.fetch(provider))) == failure.key_digest

      failure.key_failure ? failing!(failure.key_failure) : cant_search!
      true
    end
  end

  # Tests the saved key (LlmKeyTest) and records the result (tested!), as Settings and the setup
  # checklist both do. Returns the LlmKeyTest::Result.
  def test!
    LlmKeyTest.call(provider).tap { tested!(_1) }
  end

  # Records an LlmKeyTest::Result. A key that reads mail is working, and its search outcome says
  # whether it can search (a search that failed for another reason leaves that as it was). A wrong
  # key or no credits is failing. Any other outcome says nothing about the key, so changes nothing.
  # The key in use passing its test catches up on what waited for it, once for each test
  # (catch_up_due?). Saving a key alone doesn't: its test follows, and may find it failing.
  def tested!(result)
    return failing!(result.outcome) if LlmClient::Failed::KEY_FAILURES.include?(result.outcome)
    return unless PASSING_TESTS.key?(result.outcome)

    columns = { column(:failure) => nil }
    columns[column(:can_search)] = PASSING_TESTS.fetch(result.outcome) if PASSING_TESTS.fetch(result.outcome)
    setting.passed_llm_key_test = in_use?
    setting.update!(columns)
  end

  # After a Setting is saved: whether what waited for the key in use catches up. Either the key in
  # use just passed a test, or the model in use switched to another provider whose key was already
  # saved and works. A key typed with the switch waits for its test.
  def catch_up_due?
    return false unless in_use? && works?
    return true if setting.passed_llm_key_test

    provider_was = Setting::LLM_MODELS.dig(setting.llm_model_previously_was, :provider)
    setting.saved_change_to_llm_model? && provider_was != provider &&
      !setting.saved_change_to_attribute?(Setting::KEY_COLUMNS.fetch(provider))
  end

  # Before a Setting is saved: a new key clears what was known about the old one.
  def reset_if_replaced
    return unless setting.will_save_change_to_attribute?(Setting::KEY_COLUMNS.fetch(provider))

    setting[column(:failure)] = nil
    setting[column(:can_search)] = nil
  end

  private

  def column(field) = :"#{provider}_key_#{field}"
end
