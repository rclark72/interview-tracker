# Tests an Apify key as soon as it is saved, and from Test again, with Apify's two free calls
# (docs/contact-profiles-spec.md section 3), made through ApifyClient: the account, which answers
# 401 to a wrong key (https://docs.apify.com/api/v2/users-me-get), then this month's limits
# (https://docs.apify.com/api/v2/users-me-limits-get). Outcomes: :credit_left, with found holding
# the USD left and the monthly limit; :no_credit once spending reaches the limit; :wrong_key; and
# :no_network, which also covers any other answer, kept in server_said.
class ApifyKeyTest
  def self.call(key) = new(key).call

  def initialize(key)
    @key = key
  end

  def call
    client = ApifyClient.new(key: @key)
    client.get("/users/me")
    credit(client.get("/users/me/limits"))
  rescue ApifyClient::Failed => failure
    failure.kind == :wrong_key ? result(:wrong_key) : result(:no_network, server_said: failure.message)
  end

  private

  def credit(limits)
    limit = limits.dig("limits", "maxMonthlyUsageUsd").to_f
    left = [ limit - limits.dig("current", "monthlyUsageUsd").to_f, 0.0 ].max.round(2)
    result(left.positive? ? :credit_left : :no_credit, found: [ left, limit ])
  end

  def result(outcome, **facts) = KeyTestResult.new(outcome:, subject: "apify", **facts)
end
