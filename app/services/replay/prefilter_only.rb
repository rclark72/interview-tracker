module Replay
  # `bin/rails replay --prefilter-only`: the app's real Prefilter rules over the samples, in date
  # order, with no LLM call and no database. With no extraction to create Contacts or link
  # threads, an earlier labelled interview Email stands in for one: its sender counts as a known
  # Contact and its thread as linked. Known Companies are not modelled. The owner's own messages
  # skip the rules, as in the app. Exits 1 if any labelled interview Email is stopped.
  class PrefilterOnly
    Row = Data.define(:sample, :decision) do
      def sent? = decision.nil?
      def verdict = sent? ? "sent" : decision.verdict.to_s
      def rule = decision&.rule
    end

    # What replay knows so far: the senders and threads of interview Emails already replayed.
    class Known
      def initialize
        @contacts = Set.new
        @threads = Set.new
      end

      def learn(sample)
        @contacts << sample.from_address
        @threads << [ sample.inbox, sample.thread_key ]
      end

      def contact?(address) = @contacts.include?(ContactAddress.normalize(address))
      def company?(_domain) = false
      def linked_thread?(email) = @threads.include?([ email.inbox, email.thread_key ])
    end

    # The parts of an Email the rules read, built from a sample with no database.
    ReplayEmail = Data.define(:from_address, :subject, :inbox, :thread_key) do
      def from_domain = from_address.split("@", 2).last
    end

    def initialize(samples, owner_addresses:, out: $stdout)
      @samples = samples
      @owner_addresses = owner_addresses.map { ContactAddress.normalize(_1) }.to_set
      @out = out
    end

    def run
      rows = decide_all
      @out.puts PrefilterReport.new(rows, dir: @samples.dir).to_s
      rows.any? { _1.sample.interview? && _1.decision&.stop? } ? 1 : 0
    end

    private

    def decide_all
      known = Known.new
      @samples.map do |sample|
        next Row.new(sample:, decision: nil) if @owner_addresses.include?(sample.from_address)

        decision = Prefilter.decide(email_for(sample), content: content_for(sample), known:)
        known.learn(sample) if sample.interview?
        Row.new(sample:, decision:)
      end
    end

    def email_for(sample)
      ReplayEmail.new(from_address: sample.from_address, subject: sample.subject,
                      inbox: sample.inbox, thread_key: sample.thread_key)
    end

    def content_for(sample)
      Prefilter::KnownContent.new(calendar_invite: Prefilter.calendar_part?(Mail.new(sample.source)),
                                  text: Prefilter.text_of(sample.source))
    end
  end
end
