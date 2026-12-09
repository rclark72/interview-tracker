# Where a failed LinkedIn lookup or search stands (docs/contact-profiles-spec.md section 9), shared
# by LinkedinProfile and LinkedinSearch: failed with failure_reason either
# ApifyClient::Failed::COULDNT_REACH_LINKEDIN, or the Apify key's fault
# (ApifyClient::Failed::KEY_FAILURES), which waits for the key and runs again once it works.
module ApifyCallFailure
  extend ActiveSupport::Concern

  included do
    scope :waiting_for_key, -> { failed.where(failure_reason: ApifyClient::Failed::KEY_FAILURES.map(&:to_s)) }
  end

  def waiting_for_key? = failed? && ApifyClient::Failed::KEY_FAILURES.include?(failure_reason&.to_sym)

  # Holds it back for the Apify key, with no call (KeyStatus#use): while the key is failing it waits
  # for the key, failed with the key's failure; with no key saved it is left where it was, and runs
  # once a new key passes its test (ApifyKeyCatchUpJob).
  def held_back!(refusal, key)
    failed!(key.failure) if refusal == :failing
  end
  def couldnt_reach_linkedin? = failed? && failure_reason == ApifyClient::Failed::COULDNT_REACH_LINKEDIN.to_s
end
