# The Apify key (Glossary: Apify key; docs/contact-profiles-spec.md section 3), read from Setting.
# Like the LLM key it is working or failing: failing once a test or a call is refused because of
# the key, a wrong key or no credit left (ApifyClient::Failed::KEY_FAILURES), and working again once
# a new key is saved or a test passes. Kept in the plain apify_key_failure column, so pages read it
# without decrypting the key.
#
# Without a saved key Contact profiles already kept still show, but nothing else of the feature
# does and nothing is looked up or searched (section 9): the rest of the feature asks
# ApifyKey.saved?.
#
# Each test that passes catches up on what waited for the key (ApifyKeyCatchUpJob, section 9). A
# key saved where there was none (the first, or one added after the last was removed) also marks
# everyone due a search on their own to be searched once a test of it passes
# (search_everyone_due?), since none of them could be searched without it.
class ApifyKey
  # Where the owner fixes each failure in the Apify console.
  CONSOLE_KEYS_URL = "https://console.apify.com/settings/integrations".freeze
  CONSOLE_BILLING_URL = "https://console.apify.com/billing".freeze

  attr_reader :setting

  def self.saved?(setting = Setting.current) = new(setting).saved?

  def initialize(setting = Setting.current)
    @setting = setting
  end

  # Checks for a saved key without decrypting it, so pages still render if the encryption keys
  # were lost.
  def saved? = setting.read_attribute_before_type_cast(:apify_api_key).present?

  # Why the key is failing: :wrong_key or :no_credit. nil while it works.
  def failure = setting.apify_key_failure&.to_sym
  def failing? = !failure.nil?
  def works? = saved? && !failing?

  def failing!(failure)
    raise ArgumentError, "#{failure} is not the key's fault" unless ApifyClient::Failed::KEY_FAILURES.include?(failure&.to_sym)

    setting.update!(apify_key_failure: failure.to_s)
  end

  # Records a call refused because of the key (ApifyClient::Failed), only while the key that made
  # it is still the one saved, so a key saved since isn't blamed. Returns whether it was blamed.
  def refused!(failure)
    return false unless failure.key_failure && setting.persisted?

    setting.with_lock do
      next false unless ApifyClient::Failed.digest(setting.decryptable_key(:apify_api_key)) == failure.key_digest

      failing!(failure.key_failure)
      true
    end
  end

  # Tests the saved key (ApifyKeyTest) and records what it found: credit left means it works, and
  # what waited for it catches up; a wrong key or no credit marks it failing; not reaching Apify
  # says nothing about the key. Returns the KeyTestResult.
  def test!
    ApifyKeyTest.call(setting.apify_api_key).tap do |result|
      case result.outcome
      when :credit_left
        setting.update!(apify_key_failure: nil)
        ApifyKeyCatchUpJob.perform_later
      when *ApifyClient::Failed::KEY_FAILURES then failing!(result.outcome)
      end
    end
  end

  # Whether everyone due a search on their own is still to be searched, as for a first key.
  def search_everyone_due? = setting.apify_search_everyone_due?

  def searched_everyone!
    setting.update!(apify_search_everyone_due: false)
  end

  # Before a Setting is saved: a new key clears what was known about the old one, and one saved
  # where there was none makes everyone due a search. That stays due through keys replacing it
  # until a test passes and the search runs (searched_everyone!); removing the key leaves no search
  # due, and adding one again makes it due again.
  def reset_if_replaced
    return unless setting.will_save_change_to_apify_api_key?

    setting.apify_key_failure = nil
    if !saved? then setting.apify_search_everyone_due = false
    elsif !saved_before? then setting.apify_search_everyone_due = true
    end
  end

  private

  # Whether a key was saved before this change. One that can't be decrypted, because the
  # encryption keys were lost, was saved all the same.
  def saved_before?
    setting.attribute_in_database(:apify_api_key).present?
  rescue ActiveRecord::Encryption::Errors::Base
    true
  end
end
