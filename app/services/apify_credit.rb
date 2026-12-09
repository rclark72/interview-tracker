# An Apify account's credit this month, in USD (docs/contact-profiles-spec.md section 3): what has
# been spent and the monthly limit, from https://docs.apify.com/api/v2/users-me-limits-get. None is
# left once spent reaches the limit.
ApifyCredit = Data.define(:spent, :limit) do
  def left = [ limit - spent, 0 ].max
  def none_left? = spent >= limit
end
