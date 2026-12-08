require "net/imap"

# Stands in for a Net::IMAP connection to a mail server. It keeps mailboxes of messages with
# UIDs and UIDVALIDITY, answers the searches and fetches the app uses, and records every call.
# Any command that could change the server raises, so a spec fails the moment code tries one.
class FakeImap
  FetchData = Struct.new(:seqno, :attr)
  Message = Struct.new(:uid, :header, :raw, :internal_date, :attrs, keyword_init: true)
  WRITE_COMMANDS = %i[
    select store uid_store copy uid_copy move uid_move append expunge uid_expunge
    create delete rename subscribe unsubscribe setquota setacl idle
  ].freeze

  attr_reader :calls

  # The error Net::IMAP raises when a server answers NO, such as a failed login.
  def self.no(text)
    Net::IMAP::NoResponseError.new(Net::IMAP::TaggedResponse.new("A1", "NO", Net::IMAP::ResponseText.new(nil, text), ""))
  end

  # mailboxes: names that exist from the start, empty. Delivering to another creates it.
  # unknown_attrs: fetch attributes this server answers with BAD, as a server without the
  # extension would.
  # refuse_login: the text of the NO a server answers a bad password with.
  # special_use: folder name => flag, such as { "Sent Messages" => :Sent }, as LIST reports them.
  def initialize(mailboxes: [ "INBOX", "Sent", "[Gmail]/All Mail" ], unknown_attrs: [], refuse_login: nil, special_use: {})
    @refuse_login = refuse_login
    @special_use = special_use
    @mailboxes = Hash.new { |hash, name| hash[name] = { uidvalidity: 1, next_uid: 1, messages: [] } }
    mailboxes.each { @mailboxes[_1] }
    @unknown_attrs = unknown_attrs
    @calls = []
  end

  # Adds a message and returns its UID. header and raw are message text; attrs are provider
  # fetch attributes such as "X-GM-MSGID".
  def deliver(mailbox, header:, raw: nil, at: Time.utc(2026, 12, 1, 10), attrs: {})
    box = @mailboxes[mailbox]
    uid = box[:next_uid]
    box[:next_uid] += 1
    box[:messages] << Message.new(uid:, header:, raw: raw || "#{header}\r\nBody of #{uid}", internal_date: at, attrs:)
    uid
  end

  # What a server does after rebuilding a mailbox: a new UIDVALIDITY and every message renumbered.
  def renumber(mailbox)
    box = @mailboxes[mailbox]
    box[:uidvalidity] += 1
    box[:messages].each_with_index { |message, index| message.uid = 1000 + index }
    box[:next_uid] = 1000 + box[:messages].size
  end

  def uidvalidity(mailbox) = @mailboxes[mailbox][:uidvalidity]

  def commands = calls.map(&:first)

  def login(*)
    record(:login)
    raise FakeImap.no(@refuse_login) if @refuse_login
  end

  def logout = record(:logout)
  def disconnect = record(:disconnect)
  def disconnected? = false

  def examine(mailbox)
    record(:examine, mailbox)
    @current = @mailboxes.fetch(mailbox) { raise FakeImap.no("no such mailbox") }
  end

  def clear_responses(*) = nil

  def list(reference, pattern)
    record(:list, reference, pattern)
    @mailboxes.keys.map { |name| Net::IMAP::MailboxList.new([ *@special_use[name] ], "/", name) }
  end

  def responses(name)
    value = { "UIDVALIDITY" => @current[:uidvalidity], "UIDNEXT" => @current[:next_uid] }[name]
    yield(value ? [ value ] : [])
  end

  def uid_search(keys)
    record(:uid_search, keys)
    case keys
    in [ "SINCE", date ]
      since = Date.strptime(date, "%d-%b-%Y")
      messages.select { |m| m.internal_date.to_date >= since }.map(&:uid)
    in [ "UID", range ]
      # Like Gmail and Fastmail, refuse a UID range that net-imap would send as a quoted string.
      raise Net::IMAP::BadResponseError.new(response("BAD", "Could not parse command")) unless range.is_a?(Net::IMAP::SequenceSet)

      from = range.min
      found = messages.select { |m| m.uid >= from }.map(&:uid)
      found.empty? ? messages.last(1).map(&:uid) : found
    in [ "HEADER", "MESSAGE-ID", id ]
      messages.select { |m| m.header.include?(id) }.map(&:uid)
    end
  end

  def uid_fetch(uids, attrs)
    record(:uid_fetch, uids, attrs)
    raise Net::IMAP::BadResponseError.new(response("BAD", "unknown fetch attribute")) if (attrs & @unknown_attrs).any?

    messages.select { |m| uids.include?(m.uid) }.map do |message|
      FetchData.new(message.uid, attrs.to_h { |attr| fetch_attr(message, attr) })
    end
  end

  WRITE_COMMANDS.each do |command|
    define_method(command) { |*| raise "FakeImap: #{command} would change the mailbox" }
  end

  private

  def messages = @current[:messages]

  def record(*call)
    @calls << call
    nil
  end

  def fetch_attr(message, attr)
    case attr
    when "UID" then [ "UID", message.uid ]
    when "INTERNALDATE" then [ "INTERNALDATE", message.internal_date.strftime("%d-%b-%Y %H:%M:%S %z") ]
    when "BODY.PEEK[]" then [ "BODY[]", message.raw ]
    when "BODYSTRUCTURE" then [ "BODYSTRUCTURE", structure(Mail.new(message.raw)) ]
    when /\ABODY\.PEEK\[(HEADER.*)\]\z/ then [ "BODY[#{$1}]", message.header ]
    else [ attr, message.attrs[attr] ]
    end
  end

  # Builds the structure a server would report from the message text.
  def structure(part)
    if part.multipart?
      Net::IMAP::BodyTypeMultipart.new("MULTIPART", part.sub_type.to_s.upcase, part.parts.map { structure(_1) },
                                        nil, nil, nil, nil, nil)
    else
      disposition = part.content_disposition && Net::IMAP::ContentDisposition.new(
        part.content_disposition.split(";").first.strip.upcase,
        part.filename ? { "FILENAME" => part.filename } : {}
      )
      params = part.content_type_parameters.to_h.transform_keys(&:upcase)
      Net::IMAP::BodyTypeBasic.new((part.main_type || "text").upcase, (part.sub_type || "plain").upcase, params,
                                   nil, nil, "7BIT", part.body.raw_source.bytesize, nil, disposition, nil, nil, nil)
    end
  end

  def response(status, text)
    Net::IMAP::TaggedResponse.new("A1", status, Net::IMAP::ResponseText.new(nil, text), "")
  end
end
