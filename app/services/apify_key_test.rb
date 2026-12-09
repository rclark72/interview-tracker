# Tests an Apify key as soon as it is saved, and from Test again, with Apify's two free calls
# (docs/contact-profiles-spec.md section 3), made through ApifyClient: the account, which answers
# 401 to a wrong key (https://docs.apify.com/api/v2/users-me-get), then this month's limits
# (https://docs.apify.com/api/v2/users-me-limits-get). Outcomes: :credit_left and :no_credits, once
# spending reaches the limit, both with the ApifyCredit found; :wrong_key; and
# :no_network, which also covers any other answer, kept in server_said and marked server_answered,
# so the owner isn't told to check they're online when Apify did answer.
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
    return result(:wrong_key) if failure.kind == :wrong_key

    result(:no_network, server_said: failure.message, server_answered: failure.answered?)
  end

  private

  def credit(limits)
    credit = ApifyCredit.new(spent: limits.dig("current", "monthlyUsageUsd").to_f, limit: limits.dig("limits", "maxMonthlyUsageUsd").to_f)
    result(credit.none_left? ? :no_credits : :credit_left, credit:)
  end

  def result(outcome, **facts) = KeyTestResult.new(outcome:, subject: "apify", **facts)
end
