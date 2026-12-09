# Looks up the Owner profile (docs/contact-profiles-spec.md section 3) exactly as a Contact profile
# is looked up (LookUpContactProfileJob): the same retries, the same wait for a failing Apify key,
# and nothing in the Demo. Its own name so the queue says whose profile it is.
class LookUpOwnerProfileJob < LookUpContactProfileJob
end
