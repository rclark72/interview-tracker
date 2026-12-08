# frozen_string_literal: true

require_relative "../lib/sample_fetcher"
require "tmpdir"

# Stands in for Net::IMAP. Records every call; any method that could
# change the mailbox raises, so a test fails loudly if the code tries one.
class FakeImap
  FetchData = Struct.new(:seqno, :attr)

  attr_reader :calls

  # messages: { "INBOX" => [{ uid:, header:, raw:, thread: }] }
  def initialize(messages, uidvalidity: 7, thread_key: "X-GM-THRID", reject_thread: false)
    @messages = messages
    @uidvalidity = uidvalidity
    @thread_key = thread_key
    @reject_thread = reject_thread
    @calls = []
  end

  def examine(mailbox)
    @calls << [:examine, mailbox]
    @current = @messages.fetch(mailbox)
  end

  def responses(name)
    yield [@uidvalidity] if name == "UIDVALIDITY"
  end

  def uid_search(keys)
    @calls << [:uid_search, keys]
    @current.map { |m| m[:uid] }
  end

  def uid_fetch(uids, attrs)
    @calls << [:uid_fetch, uids, attrs]
    if @reject_thread && attrs.include?(@thread_key)
      raise Net::IMAP::BadResponseError.new(Net::IMAP::TaggedResponse.new("A1", "BAD", Net::IMAP::ResponseText.new(nil, "unknown"), ""))
    end

    @current.select { |m| uids.include?(m[:uid]) }.map do |m|
      attr = { "UID" => m[:uid] }
      if attrs.include?(SampleFetcher::ReadOnlyMailbox::RAW_ATTR)
        attr["BODY[]"] = m[:raw]
      else
        attr["BODY[HEADER.FIELDS (#{SampleFetcher::ReadOnlyMailbox::HEADER_FIELDS})]"] = m[:header]
        attr["INTERNALDATE"] = "01-Dec-2026 10:00:00 +0000"
        attr[@thread_key] = m[:thread] if attrs.include?(@thread_key)
      end
      FetchData.new(m[:uid], attr)
    end
  end

  %i[select store copy uid_copy move uid_move append expunge uid_expunge delete create rename uid_store].each do |m|
    define_method(m) { |*| raise "FakeImap: forbidden write call #{m}" }
  end
end

def header(from:, subject:)
  "From: #{from}\r\nSubject: #{subject}\r\nDate: Mon, 1 Dec 2026 10:00:00 +0000\r\n\r\n"
end
