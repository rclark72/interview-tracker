require "mail"

# An Email's text as the owner reads it on the Opportunity page: plain text from its stored
# source, what it added to its Conversation first, the whole message (quotes and all) behind a
# toggle, and its attachments by name. Nothing is ever loaded from the web: HTML is only ever
# turned into text. Unlike EmailPreparer, nothing is cut for length and links stay whole.
class EmailReading
  LINK_LIMIT = 2_000
  SNIPPET_LENGTH = 120

  Attachment = Data.define(:filename, :mime_type, :size)

  def initialize(email)
    @email = email
  end

  # Whether its text is stored at all: a Filtered email never has it, and other Emails may not
  # have had their source fetched yet.
  def text?
    @email.raw_source? && !mail.nil?
  end

  # What it added to its Conversation: the body without quoted history. Forwards stay whole.
  def text
    @text ||= text? ? body(cut_quotes: !forwarded?) : ""
  end

  # The whole body, quoted history included.
  def whole_text
    @whole_text ||= text? ? body(cut_quotes: false) : ""
  end

  # Whether the whole message holds more than its own text, so a "show quoted text" toggle helps.
  def quoted?
    text? && whole_text.squish != text.squish
  end

  # The first words of its own text, for a folded Conversation's line.
  def snippet
    text.squish.truncate(SNIPPET_LENGTH, separator: " ")
  end

  def attachments
    return [] unless text?

    mail.attachments.map do |part|
      Attachment.new(filename: part.filename.to_s.scrub.presence || "(unnamed)", mime_type: part.mime_type.to_s,
                     size: part.decoded.bytesize)
    end
  rescue StandardError
    []
  end

  private

  def mail
    return @mail if defined?(@mail)

    @mail = @email.raw_source? ? Mail.new(@email.raw_source.to_s) : nil
  rescue StandardError
    @mail = nil
  end

  def forwarded?
    part = text_part("text/plain") || text_part("text/html")
    QuotedText.forwarded?(mail.subject, part && decoded(part))
  rescue StandardError
    false
  end

  # The text/plain part when there is one, else the HTML part as text.
  def body(cut_quotes:)
    if (plain = text_part("text/plain"))
      text = decoded(plain)
      cut_quotes ? QuotedText.cut(text) : text.strip
    elsif (html = text_part("text/html"))
      html = cut_quotes ? QuotedText.cut_html(decoded(html)) : decoded(html)
      text = HtmlText.call(html, link_limit: LINK_LIMIT)
      cut_quotes ? QuotedText.cut(text) : text
    else
      ""
    end
  rescue StandardError
    ""
  end

  def text_part(mime_type)
    unless mail.multipart?
      own_type = mail.mime_type.to_s
      return mail if own_type.casecmp?(mime_type) || (own_type.empty? && mime_type == "text/plain")

      return nil
    end

    mail.all_parts.find { |part| part.mime_type.to_s.casecmp?(mime_type) && !part.attachment? }
  end

  def decoded(part)
    part.decoded.to_s.scrub.gsub("\r\n", "\n")
  end
end
