require "net/http"
require "resolv"
require "ipaddr"

# The colour a Company's homepage declares for itself: its theme-color meta tag, else the
# theme_color of its web manifest. Nil when it declares none, or only a near-white or near-black
# one, which would make a plain band. Brandfetch's colours need a separate API key with a small
# free quota, so they aren't used (docs/adr/0001-company-profiles-from-the-web.md).
#
# The website comes from the web, so only public http(s) hosts are fetched, a page at a time,
# with short timeouts and a size cap.
class BrandColour
  TIMEOUT = 5
  MAX_BYTES = 1_000_000
  MAX_REDIRECTS = 3

  def initialize(fetcher: method(:fetch))
    @fetcher = fetcher
  end

  def call(website)
    page = @fetcher.call(website)
    return unless page

    colour_in(theme_color(page.body)) || manifest_colour(page)
  rescue StandardError => error
    Rails.logger.info("Brand colour for #{website}: #{error.class}: #{error.message}")
    nil
  end

  # "#abc", "#aabbcc" or "#aabbccdd" to "#aabbcc", unless it is too pale or too dark for a band.
  def self.normalize(value)
    hex = value.to_s.strip.downcase[/\A#(\h{3}|\h{6}|\h{8})\z/, 1]
    return unless hex

    hex = hex.chars.map { _1 * 2 }.join if hex.size == 3
    hex = hex.first(6)
    red, green, blue = hex.scan(/../).map { _1.to_i(16) / 255.0 }
    luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
    "##{hex}" if luminance.between?(0.04, 0.85)
  end

  Page = Data.define(:url, :body)

  private

  def colour_in(value) = self.class.normalize(value)

  def theme_color(html)
    meta_tags(html).each do |tag|
      return attribute(tag, "content") if attribute(tag, "name")&.casecmp?("theme-color")
    end
    nil
  end

  def manifest_colour(page)
    href = link_tags(page.body).find { attribute(_1, "rel").to_s.split.any? { |rel| rel.casecmp?("manifest") } }
      &.then { attribute(_1, "href") }
    return unless href

    manifest = @fetcher.call(URI.join(page.url, href).to_s)
    colour_in(JSON.parse(manifest.body)["theme_color"]) if manifest
  rescue JSON::ParserError, URI::Error
    nil
  end

  def meta_tags(html) = html.to_s.scan(/<meta\b[^>]*>/i)

  def link_tags(html) = html.to_s.scan(/<link\b[^>]*>/i)

  def attribute(tag, name)
    tag[/\b#{name}\s*=\s*"([^"]*)"/i, 1] || tag[/\b#{name}\s*=\s*'([^']*)'/i, 1] || tag[/\b#{name}\s*=\s*([^\s>]+)/i, 1]
  end

  def fetch(url, redirects = MAX_REDIRECTS)
    uri = URI.parse(url.match?(%r{\A[a-z]+://}i) ? url : "https://#{url}")
    return unless %w[http https].include?(uri.scheme) && public_host?(uri.host)

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                               open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
      http.request(Net::HTTP::Get.new(uri, "Accept" => "text/html,application/json", "User-Agent" => "interview-tracker"))
    end

    case response
    when Net::HTTPRedirection
      fetch(URI.join(uri.to_s, response["location"]).to_s, redirects - 1) if redirects.positive? && response["location"]
    when Net::HTTPSuccess
      Page.new(url: uri.to_s, body: response.body.to_s.byteslice(0, MAX_BYTES))
    end
  end

  def public_host?(host)
    return false if host.blank?

    addresses = Resolv.getaddresses(host)
    addresses.any? && addresses.none? do |address|
      ip = IPAddr.new(address)
      ip.private? || ip.loopback? || ip.link_local? || address == "0.0.0.0" || address == "::"
    end
  end
end
