# Decides which incoming Emails are worth sending to the LLM (spec section 6). It favours recall.
#
# Rules, in order. The first that matches decides, and its name is kept on the Email:
# 1. pass:  ats_host, known_contact, known_company, linked_thread (headers), then
#           calendar_invite (the message's MIME structure, never its content)
# 2. stop:  noise_list, an exact sender address from config/lists/noise_senders.txt
# 3. pass:  keyword, in the subject, then the body (fetched only now)
# 4. stop:  no_match
# A stopped Email becomes a Filtered email: no body is kept. Sent mail is never put through the
# rules; it reaches the LLM by its own narrow path (spec section 8).
class Prefilter
  Decision = Data.define(:verdict, :rule) do
    def pass? = verdict == :pass
    def stop? = verdict == :stop
  end

  # What the rules may need beyond the headers, already known.
  KnownContent = Data.define(:calendar_invite, :text) do
    def calendar_invite? = calendar_invite
  end

  LIST_DIR = Rails.root.join("config/lists")

  def self.noise_senders
    @noise_senders ||= read_list("noise_senders.txt").map { ContactAddress.normalize(_1) }.to_set
  end

  def self.keyword_pattern
    @keyword_pattern ||= begin
      words = read_list("prefilter_keywords.txt").map { Regexp.escape(_1).gsub("\\ ", "\\s+") }
      /\b(?:#{words.join("|")})/i
    end
  end

  def self.read_list(name)
    File.readlines(LIST_DIR.join(name), chomp: true).map { _1.sub(/#.*/, "").strip }.reject(&:empty?)
  end

  # Decides every unprocessed incoming Email given, reading from its Inbox only what the rules need.
  # connect: ->(inbox, &block) { yields a logged-in Net::IMAP-like connection }
  def self.call(emails, connect: Imap::Session.method(:open))
    pending = emails.select { |email| email.incoming? && email.unprocessed? && email.prefilter_rule.nil? }
    pending.group_by(&:inbox).each do |inbox, inbox_emails|
      connect.call(inbox) do |imap|
        inbox_emails.group_by(&:mailbox).each do |mailbox, mailbox_emails|
          box = Imap::ReadOnlyMailbox.new(imap).open(mailbox)
          mailbox_emails.each { |email| record(email, decide(email, content: ServerContent.new(box, email))) }
        end
      end
    end
  end

  def self.record(email, decision)
    if decision.pass?
      email.update!(prefilter_rule: decision.rule)
    else
      email.update!(prefilter_rule: decision.rule, processing_state: :filtered, raw_source: nil)
    end
  end

  def self.calendar_part?(mail)
    parts = mail.multipart? ? mail.all_parts : [ mail ]
    parts.any? { CalendarInvite.calendar_part?(_1) }
  end

  # The readable text of a message source: its text parts, decoded, HTML tags removed.
  def self.text_of(source)
    mail = Mail.new(source)
    parts = mail.multipart? ? mail.all_parts.reject(&:multipart?) : [ mail ]
    # A part with no Content-Type is text/plain.
    parts.select { (_1.mime_type || "text/plain").start_with?("text/") && !CalendarInvite.calendar_part?(_1) }.map do |part|
      text = part.decoded.to_s.dup.force_encoding(Encoding::UTF_8).scrub
      part.mime_type == "text/html" ? ActionController::Base.helpers.strip_tags(text) : text
    end.join("\n")
  rescue StandardError
    source.to_s
  end

  # What the app already knows about a sender or thread: its Contacts, Companies and linked
  # threads. Replay swaps in its own (Replay::PrefilterOnly) so it never reads the database.
  module KnownFromDatabase
    module_function

    def contact?(address) = Contact.for_address(address).present?
    def company?(domain) = Company.for_domain(domain).present?
    def linked_thread?(email) = email.thread.joins(:opportunity_emails).exists?
  end

  def self.decide(email, content:, known: KnownFromDatabase)
    new(email, content, known).decide
  end

  def initialize(email, content, known)
    @email = email
    @content = content
    @known = known
  end

  def decide
    return Decision.new(:pass, "ats_host") if ExcludedDomains.reason_for(@email.from_domain) == :ats
    return Decision.new(:pass, "known_contact") if @known.contact?(@email.from_address)
    return Decision.new(:pass, "known_company") if @known.company?(@email.from_domain)
    return Decision.new(:pass, "linked_thread") if @known.linked_thread?(@email)
    return Decision.new(:pass, "calendar_invite") if @content.calendar_invite?
    return Decision.new(:stop, "noise_list") if self.class.noise_senders.include?(@email.from_address)
    return Decision.new(:pass, "keyword") if keyword?(@email.subject) || keyword?(@content.text)

    Decision.new(:stop, "no_match")
  end

  private

  def keyword?(text)
    self.class.keyword_pattern.match?(text.to_s)
  end
end
