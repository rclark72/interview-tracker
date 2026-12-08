# Finds the earlier messages a reply quotes, the way common mail clients write them, so they can
# be cut when the thread already holds them: "On … wrote:" and the lines after it, ">" lines,
# Outlook's "From:/Sent:" header block, and Gmail's HTML quote block. Forwards are left whole.
module QuotedText
  ATTRIBUTION_START = /\AOn\s/
  ATTRIBUTION_END = /wrote:\s*\z/
  OUTLOOK_SEPARATOR = /\A(-{2,}\s*Original Message\s*-{2,}|_{10,})\z/i
  OUTLOOK_FIELDS = /\A\*?(From|Sent|Date|To|Subject|Cc):\*?\s/
  FORWARD_MARKERS = /(-{2,}\s*Forwarded message\s*-{2,}|Begin forwarded message:)/i
  GMAIL_QUOTE = ".gmail_quote, blockquote[type=cite]".freeze

  module_function

  def forwarded?(subject, text)
    subject.to_s.match?(/\A\s*(fwd?|fw):/i) || text.to_s.match?(FORWARD_MARKERS)
  end

  # Plain text without the quoted history.
  def cut(text)
    lines = text.lines.map(&:chomp)
    stop = lines.each_index.find { |index| quote_start?(lines, index) }
    lines = lines.first(stop) if stop
    lines.reject { |line| line.lstrip.start_with?(">") }.join("\n").strip
  end

  # HTML without Gmail's (or Apple Mail's) quote block.
  def cut_html(html)
    document = Nokogiri::HTML(html.to_s)
    document.css(GMAIL_QUOTE).remove
    document.to_html
  end

  def quote_start?(lines, index)
    line = lines[index].strip
    return attribution?(line, lines[index + 1].to_s.strip) if line.match?(ATTRIBUTION_START)
    return true if line.match?(OUTLOOK_SEPARATOR)

    line.match?(/\A\*?From:\*?\s/) && lines[index + 1, 4].to_a.any? { |next_line| next_line.strip.match?(/\A\*?(Sent|Date):\*?\s/) }
  end

  # Mail clients wrap a long "On … wrote:" line, so it may end on the next line.
  def attribution?(line, next_line)
    line.match?(ATTRIBUTION_END) || (!next_line.empty? && "#{line} #{next_line}".match?(ATTRIBUTION_END) && next_line.length < 40)
  end
end
