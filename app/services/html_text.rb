require "nokogiri"

# Plain text from an HTML email body, for the LLM: images, styles and scripts are dropped,
# paragraphs and list items keep their shape, and links read "text (url)".
class HtmlText
  DROPPED = "head, title, style, script, img, svg, noscript".freeze
  PARAGRAPHS = %w[p div h1 h2 h3 h4 h5 h6 ul ol table blockquote pre section article header footer hr].freeze
  LINES = %w[tr dt dd].freeze

  def self.call(html, link_limit:)
    new(link_limit:).call(html)
  end

  def initialize(link_limit:)
    @link_limit = link_limit
  end

  def call(html)
    document = Nokogiri::HTML(html.to_s)
    document.css(DROPPED).remove
    text = render(document.at("body") || document)
    text.lines.map(&:strip).join("\n").gsub(/\n{3,}/, "\n\n").strip
  end

  private

  def render(node)
    return node.text.gsub(/[[:space:]]+/, " ") if node.text?
    return "" unless node.element? || node.document? || node.fragment?

    inner = node.children.map { |child| render(child) }.join
    case node.name
    when "br" then "\n"
    when "a" then link(inner, node["href"])
    when "li" then "\n- #{inner.strip}"
    when "td", "th" then "#{inner} "
    when *PARAGRAPHS then "\n\n#{inner}\n\n"
    when *LINES then "\n#{inner}\n"
    else inner
    end
  end

  def link(text, href)
    text = text.strip
    href = href.to_s.strip
    return text if href.empty? || href.start_with?("#", "mailto:") || text == href.delete_prefix("mailto:")

    url = href[0, @link_limit]
    text.empty? || text == href ? url : "#{text} (#{url})"
  end
end
