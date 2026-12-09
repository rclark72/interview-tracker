require "net/http"

# A small copy of a LinkedIn profile's photo, a Contact profile's or the Owner profile's
# (LinkedinProfile; docs/contact-profiles-spec.md sections 3 and 5), made at lookup time because
# LinkedIn's photo links expire in weeks (ADR 0003). Takes the record's smallest size of at least
# WIDTH pixels, and keeps it only when it is a plain image (TYPES, never an SVG, which could carry
# script when served) of at most MAX_BYTES. A photo that can't be fetched is no photo, not a failed
# lookup: initials show instead.
class LinkedinProfilePhoto
  WIDTH = 200
  MAX_BYTES = 100.kilobytes
  TIMEOUT = 10
  TYPES = %w[image/jpeg image/png image/webp image/gif].freeze

  # { bytes:, content_type: }, or nil.
  def call(record)
    url = url_of(record)
    return unless url

    uri = URI.parse(url)
    return unless uri.is_a?(URI::HTTPS)

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
      http.get(uri.request_uri)
    end
    content_type = response["Content-Type"].to_s.split(";").first&.strip
    return unless response.is_a?(Net::HTTPSuccess) && TYPES.include?(content_type)
    return if response.body.to_s.bytesize > MAX_BYTES || response.body.blank?

    { bytes: response.body.b, content_type: }
  rescue URI::InvalidURIError, *NetworkErrors => error
    Rails.logger.warn("Couldn't copy a LinkedIn profile photo: #{error.class}: #{error.message}")
    nil
  end

  private

  def url_of(record)
    sizes = Array(record.dig("profilePicture", "sizes")).select { _1.is_a?(Hash) && _1["url"].is_a?(String) }
    small = sizes.select { _1["width"].to_i >= WIDTH }.min_by { _1["width"].to_i } || sizes.max_by { _1["width"].to_i }
    small&.fetch("url") || [ record.dig("profilePicture", "url"), record["photo"] ].find { _1.is_a?(String) }
  end
end
