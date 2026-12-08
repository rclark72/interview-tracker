# frozen_string_literal: true

require "net/imap"
require "date"

module SampleFetcher
  # The only door to an IMAP server. It can open a mailbox read-only
  # (EXAMINE), search it, and fetch with BODY.PEEK so \Seen is never set.
  # It never calls SELECT, STORE, COPY, MOVE, APPEND, EXPUNGE or DELETE.
  class ReadOnlyMailbox
    class WriteAttempt < StandardError; end

    HEADER_FIELDS = "FROM TO SUBJECT DATE MESSAGE-ID IN-REPLY-TO"
    HEADER_ATTR = "BODY.PEEK[HEADER.FIELDS (#{HEADER_FIELDS})]"
    RAW_ATTR = "BODY.PEEK[]"

    attr_reader :uidvalidity

    def initialize(imap, thread_attr: nil)
      @imap = imap
      @thread_attr = thread_attr
    end

    def open(mailbox)
      @imap.examine(mailbox)
      @uidvalidity = @imap.responses("UIDVALIDITY") { |r| r.last }
      self
    end

    def uids_since(date)
      @imap.uid_search(["SINCE", date.strftime("%d-%b-%Y")])
    end

    # Yields one Hash per message: uid, thread, header (raw header text).
    def each_header(uids, batch_size: 200)
      attrs = [HEADER_ATTR, "INTERNALDATE"]
      attrs << @thread_attr if @thread_attr
      uids.each_slice(batch_size) do |batch|
        Array(fetch(batch, attrs)).each do |fd|
          yield(
            uid: fd.attr["UID"],
            thread: thread_of(fd),
            internal_date: fd.attr["INTERNALDATE"],
            header: body_attr(fd)
          )
        end
      end
    end

    def raw(uid)
      fd = Array(fetch([uid], [RAW_ATTR])).first
      fd && body_attr(fd)
    end

    private

    def fetch(uids, attrs)
      attrs.each do |a|
        if a.start_with?("BODY") && !a.start_with?("BODY.PEEK")
          raise WriteAttempt, "#{a} would mark messages as read; use BODY.PEEK"
        end
      end
      @imap.uid_fetch(uids, attrs)
    rescue Net::IMAP::BadResponseError
      raise unless @thread_attr && attrs.include?(@thread_attr)

      # Server doesn't know the thread attribute: carry on without threads.
      dropped = @thread_attr
      @thread_attr = nil
      @imap.uid_fetch(uids, attrs - [dropped])
    end

    def body_attr(fd)
      fd.attr.find { |k, _| k.start_with?("BODY[") }&.last
    end

    def thread_of(fd)
      return nil unless @thread_attr

      fd.attr[@thread_attr]&.to_s
    end
  end
end
