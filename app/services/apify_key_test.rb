require "net/http"

# Tests an Apify key as soon as it is saved, and from Test again, with Apify's two free calls
# (docs/contact-profiles-spec.md section 3): the account, which answers 401 to a wrong key
# (https://docs.apify.com/api/v2/users-me-get), then this month's limits
# (https://docs.apify.com/api/v2/users-me-limits-get). Outcomes: :credit_left, with found holding
# the USD left and the monthly limit; :no_credit once spending reaches the limit; :wrong_key; and
# :no_network, which also covers any other answer, kept in server_said.
class ApifyKeyTest
  TIMEOUT = 10

  def self.call(key) = new(key).call

  def initialize(key)
    @key = key
  end

  def call
    account = fetch("/users/me")
    return result(:wrong_key) if account.is_a?(Net::HTTPUnauthorized)
    return unexpected(account) unless account.is_a?(Net::HTTPOK)

    limits = fetch("/users/me/limits")
    return unexpected(limits) unless limits.is_a?(Net::HTTPOK)

    credit(JSON.parse(limits.body).fetch("data"))
  rescue *NetworkErrors => error
    result(:no_network, server_said: error.message)
  end

  private

  def fetch(path)
    uri = URI.parse("#{ApifyClient::API}#{path}")
    Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
      http.get(uri.request_uri, "Authorization" => "Bearer #{@key}")
    end
  end

  def credit(limits)
    limit = limits.dig("limits", "maxMonthlyUsageUsd").to_f
    left = [ limit - limits.dig("current", "monthlyUsageUsd").to_f, 0.0 ].max.round(2)
    result(left.positive? ? :credit_left : :no_credit, found: [ left, limit ])
  end

  # Apify's error type when it gave one (https://docs.apify.com/api/v2, "Errors").
  def unexpected(response)
    type = JSON.parse(response.body.to_s).dig("error", "type") if response.content_type == "application/json"
    result(:no_network, server_said: [ "HTTP #{response.code}", type ].compact.join(" "))
  rescue JSON::ParserError
    result(:no_network, server_said: "HTTP #{response.code}")
  end

  def result(outcome, **facts) = KeyTestResult.new(outcome:, subject: "apify", **facts)
end
