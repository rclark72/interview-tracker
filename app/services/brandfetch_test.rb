require "net/http"

# Tests a Brandfetch client ID as soon as it is saved, and from Test again: fetches one known logo
# with it and reads the x-bf-error header Brandfetch answers a bad request with. The image itself
# is thrown away, never stored or shown (ADR 0001). Outcomes: docs/onboarding-spec.md section 5.
class BrandfetchTest
  KNOWN_DOMAIN = "brandfetch.com"
  TIMEOUT = 10

  def self.call(client_id, **options)
    new(client_id, **options).call
  end

  # referer: the page logos are shown on, sent as a browser showing one would.
  def initialize(client_id, referer: nil)
    @client_id = client_id
    @referer = referer
  end

  def call
    reason = rejection(fetch)
    reason ? result(:rejected, server_said: reason) : result(:logos_work)
  rescue *NetworkErrors => error
    result(:no_network, server_said: error.message)
  end

  private

  # Redirects aren't followed: a refused request redirects to a fallback image.
  def fetch
    uri = URI.parse(Brandfetch.logo_url(KNOWN_DOMAIN, @client_id))
    Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
      http.get(uri.request_uri, { "Referer" => @referer }.compact)
    end
  end

  # Brandfetch's own reason, else anything but a 200 image.
  def rejection(response)
    return response["x-bf-error"] if response["x-bf-error"].present?
    return if response.is_a?(Net::HTTPOK) && response.content_type.to_s.start_with?("image/")

    [ "HTTP #{response.code}", response.content_type ].compact.join(" ")
  end

  def result(outcome, **facts) = KeyTestResult.new(outcome:, subject: "brandfetch", **facts)
end
