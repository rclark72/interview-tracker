# Searches LinkedIn for a Contact's Possible matches (PossibleMatchSearch;
# docs/contact-profiles-spec.md section 4), as LookUpLinkedinProfileJob looks up a LinkedIn profile.
# When it couldn't reach LinkedIn it is tried a few more times, then the search says so. When the
# Apify key is to blame (a wrong key or no credit), the call has marked the key failing and the
# search waits for the key, with no retry; while the key is already failing, it waits with no call
# at all. Nothing is searched in the Demo (ADR 0003), nor once the Apify key is removed: the search
# is left where it was, and runs once a new key passes its test (ApifyKeyCatchUpJob). A search
# dropped while it ran, by a name or Company change, finishes quietly; the Apify run is deleted all
# the same.
class SearchLinkedinJob < ApplicationJob
  ATTEMPTS = 3

  queue_as :default

  discard_on ActiveJob::DeserializationError
  discard_on PossibleMatchSearch::Gone

  retry_on ApifyClient::Failed, wait: :polynomially_longer, attempts: ATTEMPTS do |job, _error|
    search = job.arguments.first
    search.failed!(ApifyClient::Failed::COULDNT_REACH_LINKEDIN) if LinkedinSearch.exists?(search.id)
  end

  def perform(search)
    return unless Demo.allows?(:look_up_on_linkedin)

    key = ApifyKey.new
    return unless key.saved?
    return search.failed!(key.failure) if key.failing?

    PossibleMatchSearch.call(search)
  rescue ApifyClient::Failed => failure
    # A refusal of a key replaced since is tried again, as is anything else.
    raise unless failure.blamed?

    search.failed!(failure.key_failure)
  end
end
