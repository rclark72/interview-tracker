# The Apify key (Glossary: Apify key; docs/contact-profiles-spec.md section 3), read from Setting.
# One of KeyStatus's two adapters, with the LLM key: working or failing, a wrong key or no credit
# left, kept in the plain apify_key_failure column. Its one purpose is looking people up on LinkedIn
# (:look_up), which needs a saved key that isn't failing.
#
# Without a saved key Contact profiles already kept still show, but nothing else of the feature
# does and nothing is looked up or searched (section 9).
#
# Each test that passes catches up on what waited for the key (ApifyKeyCatchUpJob, section 9). A
# key saved where there was none (the first, or one added after the last was removed) also marks
# everyone due a search on their own to be searched once a test of it passes
# (search_everyone_due?), since none of them could be searched without it.
class ApifyKey
  include KeyStatus

  Failed = ApifyClient::Failed
  KEY_FAILURES = Failed::KEY_FAILURES
  PURPOSES = { look_up: %i[not_saved failing] }.freeze

  # Where the owner fixes each failure in the Apify console.
  CONSOLE_KEYS_URL = "https://console.apify.com/settings/integrations".freeze
  CONSOLE_BILLING_URL = "https://console.apify.com/billing".freeze

  attr_reader :setting

  def self.saved?(setting = Setting.current) = new(setting).saved?

  # What Settings keeps about the key besides the key itself, cleared when a new one is saved.
  def self.status_columns = %i[apify_key_failure]

  def initialize(setting = Setting.current)
    @setting = setting
  end

  def key_column = :apify_api_key
  def failure_column = :apify_key_failure
  def status_columns = self.class.status_columns
  def catch_up_job = ApifyKeyCatchUpJob

  # A refused call was made with the key saved now, as refused! checked.
  def key_for(_failure) = self.class.new(Setting.current)

  # Tests the saved key (ApifyKeyTest) and records what it found: credit left means it works, and
  # what waited for it catches up; a wrong key or no credit marks it failing; not reaching Apify
  # says nothing about the key. Returns the KeyTestResult.
  def test!
    ApifyKeyTest.call(setting.apify_api_key).tap do |result|
      case result.outcome
      when :credit_left then passed_test!
      when *KEY_FAILURES then failing!(result.outcome)
      end
    end
  end

  # Whether everyone due a search on their own is still to be searched, as for a first key.
  def search_everyone_due? = setting.apify_search_everyone_due?

  def searched_everyone!
    setting.update!(apify_search_everyone_due: false)
  end

  private

  # A new key makes everyone due a search when it was saved where there was none. That stays due
  # through keys replacing it until a test passes and the search runs (searched_everyone!);
  # removing the key leaves no search due, and adding one again makes it due again.
  def replaced
    if !saved? then setting.apify_search_everyone_due = false
    elsif !saved_before? then setting.apify_search_everyone_due = true
    end
  end

  # Whether a key was saved before this change. One that can't be decrypted, because the
  # encryption keys were lost, was saved all the same.
  def saved_before?
    setting.attribute_in_database(:apify_api_key).present?
  rescue ActiveRecord::Encryption::Errors::Base
    true
  end
end
