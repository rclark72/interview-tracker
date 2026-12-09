# One provider's LLM key (Glossary: LLM key), read from Setting (onboarding spec, section 7). One of
# KeyStatus's two adapters, with the Apify key: working or failing, a wrong key or no credits (the
# key test's outcomes of the same names). Rate limits and network errors don't count. Whether it
# can search the web is known from its last test, or a lookup refused for billing: yes, no (a free
# Gemini key) or unknown.
#
# Its purposes: extraction needs a saved key that isn't failing; a lookup on the web (Company
# profiles, web findings) also needs one not known to be unable to search. Refused calls come from
# LlmClient (LlmKey.refused!).
#
# When the key in use passes a test, or the model in use switches to a provider whose saved key
# works, what waited for it catches up (LlmKeyCatchUpJob; the switch is catch_up_due?).
#
# Kept in plain Setting columns, <provider>_key_failure and <provider>_key_can_search.
class LlmKey
  include KeyStatus

  Failed = LlmClient::Failed
  KEY_FAILURES = Failed::KEY_FAILURES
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
    return false unless failure.provider

    new(setting, failure.provider).refused!(failure)
  end

  def initialize(setting, provider = setting.llm_provider)
    raise KeyError, "unknown LLM provider #{provider}" unless Setting::LLM_PROVIDERS.key?(provider)

    @setting = setting
    @provider = provider
  end

  def name = Setting::LLM_PROVIDERS.fetch(provider)
  def in_use? = provider == setting.llm_provider

  def key_column = Setting::KEY_COLUMNS.fetch(provider)
  def failure_column = column(:failure)
  def status_columns = [ column(:failure), column(:can_search) ]
  def catch_up_job = LlmKeyCatchUpJob

  # The key a refused call was made with: its provider's.
  def key_for(failure) = self.class.new(Setting.current, failure.provider)

  def failure_headline = (self.class.failure_headline(provider, failure) if failing?)

  # Whether it can search the web, so look up Company profiles: :yes, :no or :unknown.
  def can_search = setting[column(:can_search)]&.to_sym || :unknown
  # Known to search: what was skipped because it couldn't catches up (LlmKeyCatchUpJob).
  def searches? = can_search == :yes

  # A search was refused for want of billing (LlmClient::Failed kind :cant_search).
  def cant_search!
    setting.update!(column(:can_search) => "no")
  end

  # Tests the saved key (LlmKeyTest) and records the result (tested!), as Settings and the setup
  # checklist both do. Returns the LlmKeyTest::Result.
  def test!
    LlmKeyTest.call(provider).tap { tested!(_1) }
  end

  # Records an LlmKeyTest::Result. A key that reads mail is working (passed_test!), and its search
  # outcome says whether it can search (a search that failed for another reason leaves that as it
  # was). A wrong key or no credits is failing. Any other outcome says nothing about the key, so
  # changes nothing. Only the key in use passing catches up: saving a key alone doesn't, as its test
  # follows and may find it failing.
  def tested!(result)
    return failing!(result.outcome) if KEY_FAILURES.include?(result.outcome)
    return unless PASSING_TESTS.key?(result.outcome)

    searches = PASSING_TESTS.fetch(result.outcome)
    passed_test!(searches ? { column(:can_search) => searches } : {})
  end

  # After a Setting is saved: whether what waited for the key in use catches up because the model
  # in use switched to another provider whose key was already saved and works. A key typed with
  # the switch waits for its test, which catches up when it passes.
  def catch_up_due?
    return false unless in_use? && works?

    provider_was = Setting::LLM_MODELS.dig(setting.llm_model_previously_was, :provider)
    setting.saved_change_to_llm_model? && provider_was != provider && !setting.saved_change_to_attribute?(key_column)
  end

  private

  def refused_for?(reason) = reason == :cant_search ? can_search == :no : super

  # A search refused for want of billing is put down to the key too.
  def blames?(failure) = super || failure.kind == :cant_search

  def blame!(failure) = failure.key_failure ? super : cant_search!

  def catches_up? = in_use?

  def column(field) = :"#{provider}_key_#{field}"
end
