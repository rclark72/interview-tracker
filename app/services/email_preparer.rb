require "mail"

# Turns a stored Email's source into the text the LLM is given, and saves it on the Email with
# the version of these rules (release one spec, section 7). Bump VERSION whenever the output
# changes, so replay re-runs the Emails it affects.
class EmailPreparer
  VERSION = 1
  URL_LIMIT = 200
  BODY_LIMIT = 12_000
  THREAD_SHOWN = 5
  THREAD_TEXT_LIMIT = 400
  URL = %r{https?://[^\s<>()"]+}

  def self.call(email)
    new(email).call
  end

  def initialize(email)
    raise ArgumentError, "Email #{email.id} needs its source fetched first (EmailSources)" unless email.raw_source?

    @email = email
    @mail = Mail.new(email.raw_source.to_s)
  end

  def call
    full_body = body(cut_quotes: cut_quotes?)
    cut = full_body.length > BODY_LIMIT
    kept = cut ? "#{full_body[0, BODY_LIMIT]}\n\n[cut: #{full_body.length - BODY_LIMIT} characters left out]" : full_body
    text = [ header_lines.join("\n"), thread_section, attachment_section, "Body:\n#{kept}" ].compact.join("\n\n")
    @email.update!(prepared_text: text, preparer_version: VERSION, prepared_text_cut: cut)
    text
  end

  # What this Email added to its thread: its body without quoted history (forwards stay whole).
  def new_text
    body(cut_quotes: !forwarded?)
  end

  private

  def header_lines
    [
      "Inbox: #{@email.inbox.address}",
      "From: #{addresses(:from).first || @email.from_address}",
      ("To: #{addresses(:to).join(', ')}" if addresses(:to).any?),
      ("Cc: #{addresses(:cc).join(', ')}" if addresses(:cc).any?),
      "Date: #{date.strftime('%a, %-d %b %Y %H:%M %:z')}",
      "Subject: #{@mail.subject.to_s.scrub}",
      ("Bulk mail: yes (List-Unsubscribe or Precedence: bulk is present)" if bulk?)
    ].compact
  end

  def addresses(name)
    field = @mail[name]
    return [] unless field.respond_to?(:addrs)

    field.addrs.filter_map do |addr|
      next if addr.address.blank?

      addr.display_name.present? ? "#{addr.display_name.scrub} <#{addr.address}>" : addr.address
    end
  rescue StandardError
    []
  end

  def bulk?
    @email.bulk? || EmailHeaders.new(@email.raw_source).bulk?
  end

  def date
    @mail.date.is_a?(DateTime) ? @mail.date : @email.sent_at
  rescue StandardError
    @email.sent_at
  end

  def thread_section
    earlier = earlier_emails.to_a
    return if earlier.empty?

    shown = earlier.last(THREAD_SHOWN)
    hidden = earlier.size - shown.size
    title = "Thread: #{pluralize(earlier.size, 'earlier message')}"
    title += ", the #{hidden == 1 ? 'oldest' : "#{hidden} oldest"} not shown" if hidden.positive?
    [ title, *shown.map { |email| "- #{thread_line(email)}" } ].join("\n")
  end

  def thread_line(email)
    sender = email.from_name.present? ? "#{email.from_name} <#{email.from_address}>" : email.from_address
    date = local_time(email).strftime("%a, %-d %b %Y %H:%M %:z")
    line = "#{date}, #{sender}, #{email.sent? ? "owner's" : 'theirs'}"

    if email.filtered?
      "#{line}, filtered, subject: #{email.subject}"
    elsif !email.raw_source?
      "#{line}, text not stored, subject: #{email.subject}"
    else
      text = EmailPreparer.new(email).new_text.squish
      "#{line}: #{text[0, THREAD_TEXT_LIMIT].strip}"
    end
  end

  def local_time(email)
    email.sent_at.getlocal(email.time_zone_offset.presence || "+00:00")
  rescue ArgumentError
    email.sent_at.utc
  end

  def pluralize(count, noun)
    "#{count} #{count == 1 ? noun : noun.pluralize}"
  end

  # Calendar invites are read by code, so only other attachments are listed, never their contents.
  def attachment_section
    listed = @mail.attachments.reject { |part| part.mime_type.to_s.casecmp?("text/calendar") }
    return if listed.empty?

    lines = listed.map { |part| "- #{part.filename.to_s.scrub} (#{part.mime_type}, #{size(part.decoded.bytesize)})" }
    "Attachments:\n#{lines.join("\n")}"
  end

  def size(bytes)
    return "#{bytes} bytes" if bytes < 1.kilobyte
    return "#{(bytes / 1.kilobyte.to_f).round} KB" if bytes < 1.megabyte

    "#{(bytes / 1.megabyte.to_f).round(1)} MB"
  end

  # The text/plain part when there is one, else the HTML part as text.
  def body(cut_quotes:)
    text = if (plain = text_part("text/plain"))
      cut_quotes ? QuotedText.cut(decoded(plain)) : decoded(plain)
    elsif (html = text_part("text/html"))
      html = cut_quotes ? QuotedText.cut_html(decoded(html)) : decoded(html)
      text = HtmlText.call(html, link_limit: URL_LIMIT)
      cut_quotes ? QuotedText.cut(text) : text
    else
      ""
    end
    text.gsub(URL) { |url| url[0, URL_LIMIT] }.strip
  end

  # A quote is the only context the LLM has for an earlier message that isn't stored with its
  # text, so it is cut only when every earlier message is. Forwards are never cut.
  def cut_quotes?
    return @cut_quotes if defined?(@cut_quotes)

    @cut_quotes = !forwarded? && history_stored?
  end

  def forwarded?
    plain = text_part("text/plain") || text_part("text/html")
    QuotedText.forwarded?(@mail.subject, plain && decoded(plain))
  end

  def history_stored?
    headers = EmailHeaders.new(@email.raw_source)
    referenced = [ *headers.references, headers.in_reply_to ].compact.uniq
    earlier = earlier_emails.to_a
    return false if earlier.empty? && referenced.empty?

    stored = Email.where(message_id: referenced).where.not(raw_source: nil).count
    stored == referenced.size && earlier.all?(&:raw_source?)
  end

  def earlier_emails
    @email.thread.where(sent_at: ...@email.sent_at).where.not(id: @email.id)
  end

  def text_part(mime_type)
    return (@mail if @mail.mime_type.to_s.casecmp?(mime_type) || (@mail.mime_type.nil? && mime_type == "text/plain")) unless @mail.multipart?

    @mail.all_parts.find { |part| part.mime_type.to_s.casecmp?(mime_type) && !part.attachment? }
  end

  def decoded(part)
    part.decoded.to_s.scrub.gsub("\r\n", "\n")
  end
end
