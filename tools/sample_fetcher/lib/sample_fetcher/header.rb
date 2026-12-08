# frozen_string_literal: true

require "base64"

module SampleFetcher
  # Just enough header parsing to list candidates: unfolds lines and
  # decodes RFC 2047 encoded words (=?utf-8?B?...?= / =?utf-8?Q?...?=).
  module Header
    module_function

    def parse(text)
      fields = {}
      text.to_s.gsub(/\r?\n[ \t]+/, " ").each_line do |line|
        name, value = line.split(":", 2)
        next unless value

        fields[name.strip.downcase] ||= decode(value.strip)
      end
      fields
    end

    def decode(value)
      value
        .gsub(/(\?=)\s+(=\?)/, '\1\2')
        .gsub(/=\?([^?]+)\?([BbQq])\?([^?]*)\?=/) do
          charset, enc, data = Regexp.last_match.captures
          bytes = if enc.casecmp?("B")
                    Base64.decode64(data)
                  else
                    data.tr("_", " ").gsub(/=([0-9A-Fa-f]{2})/) { Regexp.last_match(1).hex.chr }
                  end
          bytes.force_encoding(charset).encode("UTF-8", invalid: :replace, undef: :replace)
        rescue ArgumentError, Encoding::ConverterNotFoundError
          bytes.to_s.force_encoding("UTF-8").scrub
        end
        .force_encoding("UTF-8").scrub
    end

    def sender_domain(from)
      from.to_s[/@([A-Za-z0-9.-]+)/, 1].to_s.downcase
    end
  end
end
