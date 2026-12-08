# One poll of one Inbox, over a single IMAP login (spec section 5):
#
# 1. InboxSync stores the headers of new mail. The first run is the 2-month backfill.
# 2. The Prefilter decides each new incoming Email, fetching a body only when its rules need one.
# 3. Bodies are fetched for incoming Emails that passed, and for the owner's sent mail in threads
#    linked to an Opportunity, so the thread summary can quote it, and for sent mail the narrow
#    sent-mail call will read while a Deadline is open (SentMailDeadlines). A sent message that
#    becomes related only later is picked up by the next poll.
#
# Extraction is not run here: SyncInboxesJob hands over once every Inbox is read.
#
# A refused login marks the Inbox failing. A network error is kept on the Inbox and the next poll
# tries again. Either way the backfill isn't recorded as done until a sync completes.
class InboxPoll
  # A poll that is still marked running after this long is taken to have died.
  STALE_AFTER = 30.minutes

  Result = Data.define(:status, :created, :error) do
    def ok? = status == :ok
  end

  def self.call(inbox, **options)
    new(inbox, **options).call
  end

  # connect: ->(inbox, &block) { yields a logged-in Net::IMAP-like connection }
  def initialize(inbox, connect: Imap::Session.method(:open))
    @inbox = inbox
    @connect = connect
  end

  def call
    return Result.new(status: :busy, created: 0, error: nil) unless claim

    begin
      poll
    ensure
      Inbox.where(id: @inbox.id).update_all(syncing_since: nil)
    end
  end

  private

  # Marks the Inbox as being read, unless another poll is reading it. One UPDATE, so two
  # pollers can't both win.
  def claim
    now = Time.current
    Inbox.where(id: @inbox.id)
         .where("syncing_since IS NULL OR syncing_since < ?", now - STALE_AFTER)
         .update_all(syncing_since: now) == 1
  end

  def poll
    result = nil
    @connect.call(@inbox) do |imap|
      session = ->(_inbox, &block) { block.call(imap) }
      result = InboxSync.call(@inbox, connect: session)
      next unless result.ok?

      Prefilter.call(undecided.to_a, connect: session)
      EmailSources.fetch(needing_source, connect: session)
    end
    return Result.new(status: :error, created: result.created, error: result.error) unless result.ok?

    @inbox.update!(backfilled_at: Time.current) unless @inbox.backfilled_at?
    Result.new(status: :ok, created: result.created, error: nil)
  rescue Imap::Session::LoginRefused => error
    @inbox.failing!(error.message)
    Result.new(status: :error, created: result&.created.to_i, error:)
  rescue *Imap::Session::NETWORK_ERRORS => error
    @inbox.update!(last_error: error.message.truncate(1_000))
    Result.new(status: :error, created: result&.created.to_i, error:)
  end

  def undecided
    @inbox.emails.incoming.unprocessed.where(prefilter_rule: nil).order(:sent_at)
  end

  def needing_source
    passed = @inbox.emails.incoming.unprocessed.where.not(prefilter_rule: nil)
    linked_threads = @inbox.emails.joins(:opportunity_emails).select(:thread_key)
    sent_in_linked = @inbox.emails.sent.where(thread_key: linked_threads)

    stored = passed.or(sent_in_linked).where(raw_source: nil).to_a
    (stored + SentMailDeadlines.needing_source(@inbox)).uniq.sort_by(&:sent_at)
  end
end
