require "net/http"

# Tests a Brandfetch client ID as soon as it is saved, and from Test again: fetches one known logo
# with it and reads the x-bf-error header Brandfetch answers a bad request with. The image itself
# is thrown away. Copy: docs/onboarding-spec.md section 5 and issue #113.
class BrandfetchTest
  KNOWN_DOMAIN = "brandfetch.com"
  TIMEOUT = 10
  NETWORK_ERRORS = [ IOError, SystemCallError, SocketError, OpenSSL::SSL::SSLError, Timeout::Error ].freeze
  # x-bf-error reasons in the owner's words; any other reason is shown as Brandfetch gives it.
  REASONS = {
    "client_id_required" => "no client ID",
    "client_id_invalid_signature" => "invalid client ID",
    "hotlink_blocked" => "hotlinking blocked",
    "quota_exceeded" => "quota exceeded"
  }.freeze
  FIX_URL = "https://developers.brandfetch.com/register"

  def self.call(client_id, **options)
    new(client_id, **options).call
  end

  # referer: the page logos are shown on, sent as a browser showing one would.
  def initialize(client_id, referer: nil)
    @client_id = client_id
    @referer = referer
  end

  def call
    response = fetch
    reason = response["x-bf-error"].presence
    reason ||= "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
    return result(outcome: :logos_work, ok: true, message: "Logos work.") unless reason

    result(outcome: :rejected, ok: false, server_said: reason,
           message: "Brandfetch rejected this client ID (#{REASONS.fetch(reason, reason)}). Copy it again from the Brandfetch dashboard.",
           fix_label: "Open Brandfetch", fix_url: FIX_URL)
  rescue *NETWORK_ERRORS => error
    result(outcome: :no_network, ok: false, server_said: error.message,
           message: "Couldn't reach Brandfetch. Check this computer is online, then Test again.")
  end

  private

  # Redirects aren't followed: a refused request redirects to a fallback image.
  def fetch
    uri = URI.parse(Brandfetch.logo_url(KNOWN_DOMAIN, @client_id))
    Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
      http.get(uri.request_uri, { "Referer" => @referer }.compact)
    end
  end

  def result(**attributes) = KeyTestResult.new(for_form: "brandfetch", **attributes)
end
