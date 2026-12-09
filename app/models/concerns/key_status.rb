# Whether one of the owner's keys can be used, and what follows when it can't (Glossary: LLM key,
# Apify key). Two adapters include it: LlmKey and ApifyKey. Each key is working or failing: failing
# once a test or a call is refused because of the key (a wrong key or no credits, KEY_FAILURES),
# and working again once a new key is saved or a test passes. Kept in plain Setting columns, so pages
# read the status without decrypting the key.
#
# Callers ask by purpose (refusal, allows?) rather than reading the status, and make their calls
# through use, which holds the record back for the key instead of calling while the key can't be
# used, and when a call is refused because of it. A refused call is recorded here (refused!), and
# only blames the key that made it, so a key saved since isn't blamed for the old one's refusal.
# Each passing test catches up on what waited for the key (passed_test!). Nothing here knows about
# the Demo: callers ask Demo.allows? too.
#
# An adapter defines setting, key_column, failure_column, status_columns, catch_up_job, and the
# constants PURPOSES (each purpose's reasons for refusal, checked in order) and KEY_FAILURES; and
# key_for(failure), the key a refused call was made with. It may extend refused_for? with reasons
# of its own, blame! with refusals other than the key failing, and replaced with more to clear
# when a new key is saved.
module KeyStatus
  # Checks for a saved key without decrypting it, so pages still render if the encryption keys were
  # lost.
  def saved? = setting.read_attribute_before_type_cast(key_column).present?

  # Why the key is failing: :wrong_key or :no_credits. nil while it works.
  def failure = setting[failure_column]&.to_sym
  def failing? = !failure.nil?

  # Saved and not failing.
  def works? = saved? && !failing?

  # Why the key can't be used for purpose (PURPOSES): :not_saved, :failing, or a reason of the
  # adapter's own. nil when it can.
  def refusal(purpose) = self.class::PURPOSES.fetch(purpose).find { refused_for?(_1) }
  def allows?(purpose) = refusal(purpose).nil?

  # Makes a call with the key for purpose (the block), or holds the record back for the key with
  # no call: hold_back is called with the refusal and the key, both when the key can't be used for
  # purpose and when the call is refused because of the key. Any other failure, or a refusal of a
  # key replaced since, is raised for the caller to retry. Returns the block's value, or nil when
  # held back.
  def use(purpose, hold_back:)
    if (refused = refusal(purpose))
      hold_back.call(refused, self)
      return
    end

    yield
  rescue self.class::Failed => failure
    raise unless failure.blamed?

    hold_back.call(failure.refusal, key_for(failure))
    nil
  end

  # The key is to blame for a call or test that failed: failure is :wrong_key or :no_credits.
  def failing!(failure)
    raise ArgumentError, "#{failure} is not the key's fault" unless self.class::KEY_FAILURES.include?(failure&.to_sym)

    setting.update!(failure_column => failure.to_s)
  end

  # Records a call refused because of the key (the adapter's Failed), only while the key that made
  # it is still the one saved. Returns whether the key was blamed.
  def refused!(failure)
    return false unless blames?(failure) && setting.persisted?

    setting.with_lock do
      next false unless failure.class.digest(setting.decryptable_key(key_column)) == failure.key_digest

      blame!(failure)
      true
    end
  end

  # A test passed: the key works, with columns of what else it found, and what waited for it
  # catches up, once for each test that passes.
  def passed_test!(columns = {})
    setting.update!(columns.merge(failure_column => nil))
    catch_up_job.perform_later if catches_up?
  end

  # Before a Setting is saved: a new key clears what was known about the old one.
  def reset_if_replaced
    return unless setting.will_save_change_to_attribute?(key_column)

    status_columns.each { setting[_1] = nil }
    replaced
  end

  private

  def refused_for?(reason)
    case reason
    when :not_saved then !saved?
    when :failing then failing?
    else raise ArgumentError, "unknown refusal #{reason}"
    end
  end

  # Whether failure is one the key can be blamed for.
  def blames?(failure) = !failure.key_failure.nil?

  def blame!(failure) = failing!(failure.key_failure)

  # Whether a passing test catches up.
  def catches_up? = true

  # More to clear, or set, when a new key is saved.
  def replaced; end
end
