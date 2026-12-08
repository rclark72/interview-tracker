require "net/imap"

module Imap
  # The only door to an IMAP server. Every call goes through #command, which allows read-only
  # commands alone: a mailbox is opened with EXAMINE, never SELECT, and bodies are fetched with
  # BODY.PEEK so \Seen is never set. Grown from tools/sample_fetcher's ReadOnlyMailbox.
  class ReadOnlyMailbox
    class WriteAttempt < StandardError; end

    READ_ONLY_COMMANDS = %i[clear_responses examine list responses uid_search uid_fetch].freeze
    HEADER_ATTR = "BODY.PEEK[HEADER.FIELDS (#{EmailHeaders::FIELDS.join(' ')})]".freeze
    RAW_ATTR = "BODY.PEEK[]".freeze

    attr_reader :mailbox, :uidvalidity, :uidnext

    # extra_attrs: provider fetch attributes such as X-GM-MSGID or THREADID. One the server
    # rejects is dropped and the fetch carries on without it.
    def initialize(imap, extra_attrs: [])
      @imap = imap
      @extra_attrs = extra_attrs.compact
    end

    def open(mailbox)
      # Responses pile up per connection: drop the previous mailbox's before reading this one's.
      command(:clear_responses)
      command(:examine, mailbox)
      @mailbox = mailbox
      @uidvalidity = command(:responses, "UIDVALIDITY") { |r| r.last }&.to_i
      @uidnext = command(:responses, "UIDNEXT") { |r| r.last }&.to_i
      self
    end

    # Every folder on the server as [name, flags], flags such as :Sent or :Archive (RFC 6154).
    def folders
      Array(command(:list, "", "*")).map { [ _1.name, Array(_1.attr) ] }
    end

    def uids_since(date)
      command(:uid_search, [ "SINCE", date.strftime("%d-%b-%Y") ]).sort
    end

    # "n:*" always matches the newest message, even when its UID is below n. The range goes as a
    # SequenceSet: net-imap sends a plain String quoted ("n:*"), which Gmail and Fastmail refuse.
    def uids_after(uid)
      command(:uid_search, [ "UID", Net::IMAP::SequenceSet["#{uid + 1}:*"] ]).select { |found| found > uid }.sort
    end

    def uids_with_message_id(message_id)
      command(:uid_search, [ "HEADER", "MESSAGE-ID", message_id ])
    end

    # Yields one Hash per message: uid, internal_date, header (raw text) and the extra attributes.
    def each_header(uids, batch_size: 200)
      uids.each_slice(batch_size) do |batch|
        Array(fetch(batch, [ "UID", HEADER_ATTR, "INTERNALDATE", *@extra_attrs ])).each do |data|
          yield(
            uid: data.attr["UID"],
            internal_date: data.attr["INTERNALDATE"],
            header: body_of(data),
            attrs: data.attr.slice(*@extra_attrs).transform_values { |value| value&.to_s }
          )
        end
      end
    end

    # The MIME structure of one message (a Net::IMAP::BodyStructure), without its content.
    def structure(uid)
      data = Array(fetch([ uid ], [ "UID", "BODYSTRUCTURE" ])).first
      data&.attr&.fetch("BODYSTRUCTURE", nil)
    end

    # Where a stored message sits now. A UID is only good within its UIDVALIDITY; after a
    # change, the message is found again by its Message-ID.
    def current_uid(uid:, uidvalidity:, message_id:)
      return uid if uidvalidity == self.uidvalidity

      uids_with_message_id(message_id).first
    end

    def raw(uid)
      data = Array(fetch([ uid ], [ "UID", RAW_ATTR ])).first
      data && body_of(data)
    end

    private

    def command(name, *args, &block)
      raise WriteAttempt, "#{name} is not a read-only IMAP command" unless READ_ONLY_COMMANDS.include?(name)

      @imap.public_send(name, *args, &block)
    end

    def fetch(uids, attrs)
      attrs.grep(/\ABODY(?!STRUCTURE)/).each do |attr|
        raise WriteAttempt, "#{attr} would mark messages as read; use BODY.PEEK" unless attr.start_with?("BODY.PEEK")
      end
      command(:uid_fetch, uids, attrs)
    rescue Net::IMAP::BadResponseError
      optional = attrs & @extra_attrs
      raise if optional.empty?

      # The server doesn't know a provider attribute: carry on without it.
      @extra_attrs -= optional
      command(:uid_fetch, uids, attrs - optional)
    end

    def body_of(data)
      data.attr.find { |key, _| key.start_with?("BODY[") }&.last
    end
  end
end
