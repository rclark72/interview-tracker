module Replay
  # `bin/rails replay`: the app's real prefilter, preparation, extraction and applying code over the
  # samples, in date order, against whatever database is connected. The command connects an empty
  # throwaway one first (Replay::ThrowawayDatabase), so earlier Emails create the Opportunities
  # later ones must match, and the real database is never written.
  #
  # Each sample becomes an Email in an Inbox of the owner's. The owner's own messages are stored
  # with their text, so thread summaries can quote them, and get no call: the narrow sent-mail call
  # needs open Deadlines, which don't exist until the Follow-ups slice. Incoming ones go through
  # the Prefilter; those it passes are prepared, sent to the LLM and applied.
  class FullRun
    # What happened to one sample, read straight after it was applied.
    # answer is what the LLM said, as saved for reuse, or nil when no call was made.
    Outcome = Data.define(:sample, :sent, :prefilter_rule, :filtered, :relevant, :reason, :error, :cut,
                          :landed, :answer) do
      def classified? = !sent && (filtered || !relevant.nil?)
      def relevant? = relevant == true
      def incoming_interview? = sample.interview? && !sent
      # The LLM call failed or its answer was refused, so the Email was not classified.
      def llm_error? = !sent && !filtered && relevant.nil?
      def llm_classified? = !sent && !filtered && !relevant.nil?
      def missed? = incoming_interview? && !relevant? && !llm_error?
      def passed_lookalike? = sample.lookalike? && relevant?

      # One line for this sample's result, compared between runs.
      def verdict
        return "sent" if sent
        return "filtered (#{prefilter_rule})" if filtered
        return "error: #{error.lines.first.strip}" if relevant.nil?
        return "lookalike" unless relevant

        "relevant: " + landed.map { |o| "##{o[:id]} #{[ o[:company] || '-', o[:role] || '-', o[:stage] ].join(', ')}" }.join("; ")
      end

      def reused? = answer&.fetch(:reused) == true
      def failed? = !answer.nil? && answer[:raw_answer].nil?
      def new_call? = !answer.nil? && !reused? && !failed?

      def to_h = { file: sample.file, label: sample.label, result: verdict, cut:, answer: }

      # Why it wasn't counted as interview mail.
      def why
        return "prefilter: #{prefilter_rule}" if filtered
        return error.to_s if relevant.nil?

        reason.to_s
      end
    end

    # since: the saved run to compare with, by id or the start of one; else the latest.
    def initialize(samples, llm:, owner_addresses:, fresh: false, since: nil, out: $stdout)
      @samples = samples
      @runs = Runs.new(samples.dir)
      @previous = since ? @runs.find(since) : @runs.latest
      @llm = Answers.new(llm, saved: @runs.answers, fresh:)
      @owner_addresses = owner_addresses.map { ContactAddress.normalize(_1) }.uniq
      @out = out
    end

    def run
      raise Error, "Replay needs an empty database, and this one holds Emails." if Email.exists?

      started_at = Time.current
      clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @files = {}
      outcomes = @samples.each_with_index.map { |sample, index| replay(sample, index) }
      run = {
        id: @runs.new_id(started_at, @llm.model), model: @llm.model, provider: @llm.provider,
        prompt_version: Extraction::Prompt::VERSION, preparer_version: EmailPreparer::VERSION,
        started_at: started_at.iso8601(3), duration_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - clock) * 1000).round,
        emails: outcomes.map(&:to_h)
      }
      report = FullReport.new(outcomes, dir: @samples.dir, run:, previous: @previous, opportunities:).to_s
      @runs.save(run, report)
      @out.puts report
      0
    end

    private

    def replay(sample, index)
      email = store(sample, index)
      return outcome(sample, email, sent: true) if email.sent?

      decision = Prefilter.decide(email, content: content_for(sample))
      Prefilter.record(email, decision)
      return outcome(sample, email) if decision.stop?

      EmailPreparer.call(email)
      extraction = ExtractionCall.main(email, client: @llm.for(email))
      landed = extraction.answered? ? ExtractionApplier.call(extraction) : []
      outcome(sample, email.reload, extraction:, landed:)
    end

    def outcome(sample, email, sent: false, extraction: nil, landed: [])
      Outcome.new(sample:, sent:, prefilter_rule: email.prefilter_rule, filtered: email.filtered?,
                  relevant: email.checked? ? email.relevant : nil, reason: email.relevance_reason,
                  error: extraction&.error, cut: email.prepared_text_cut?, landed: landed.map { snapshot(_1) },
                  answer: extraction && answer(extraction))
    end

    def answer(extraction)
      {
        model: extraction.model, prompt_version: extraction.prompt_version, prepared_text_sha256: @llm.digest,
        raw_answer: extraction.raw_answer, input_tokens: extraction.input_tokens, output_tokens: extraction.output_tokens,
        duration_ms: extraction.duration_ms, reused: @llm.reused, error: extraction.error
      }
    end

    # What extraction made, for the owner to eyeball: Participants and Interviews have no labels.
    def opportunities
      Opportunity.includes(:company, :agency, :emails, participants: :contact, interviews: :contacts).order(:id).map do |opportunity|
        {
          id: opportunity.id, name: opportunity.display_name, agency: opportunity.agency&.name,
          role: opportunity.role_title, stage: opportunity.stage,
          participants: opportunity.participants.map { "#{_1.contact.display_name} (#{_1.part})" },
          interviews: opportunity.interviews_in_order.map { interview_text(_1) },
          files: opportunity.emails.sort_by(&:sent_at).map { @files[_1.id] }
        }
      end
    end

    def interview_text(interview)
      [ interview.kind, interview.status, interview.local_starts_at&.iso8601,
        interview.contacts.map(&:display_name).join(" and ").presence ].compact.join(", ")
    end

    def snapshot(opportunity)
      opportunity.reload
      { id: opportunity.id, company: opportunity.company_name, role: opportunity.role_title, stage: opportunity.stage }
    end

    def store(sample, index)
      headers = sample.headers
      from = headers.from
      inbox = inbox_for(sample.inbox)
      sent = @owner_addresses.include?(ContactAddress.normalize(from[:address]))
      email = inbox.emails.create!(
        message_id: unique_message_id(headers), from_address: from[:address], from_name: from[:name],
        to_addresses: headers.to, cc_addresses: headers.cc, subject: headers.subject,
        sent_at: headers.date || Time.current, time_zone_offset: headers.date&.zone,
        in_reply_to: headers.in_reply_to, references_header: headers.references.join(" ").presence,
        thread_key: sample.thread_key, direction: sent ? :sent : :incoming, bulk: headers.bulk?,
        mailbox: inbox.mailboxes.first, uidvalidity: 1, uid: index + 1, raw_source: sample.source
      )
      @files[email.id] = sample.file
      email
    end

    # The same message saved twice, from two Inboxes, is kept as two Emails.
    def unique_message_id(headers)
      id = headers.message_id || headers.fallback_message_id
      Email.exists?(message_id: id) ? "#{id.delete_suffix('>')}-#{SecureRandom.hex(4)}>" : id
    end

    # One Inbox per provider the samples came from, holding the owner's addresses in turn, so the
    # applier knows which recipients are the owner.
    def inbox_for(provider)
      provider = Inbox::PROVIDERS.key?(provider) ? provider : "gmail"
      @inboxes ||= {}
      @inboxes[provider] ||= begin
        unused = @owner_addresses - Inbox.pluck(:address)
        Inbox.create!(provider:, address: unused.first || "owner-#{provider}@replay.invalid")
      end
    end

    def content_for(sample)
      Prefilter::KnownContent.new(calendar_invite: Prefilter.calendar_part?(Mail.new(sample.source)),
                                  text: Prefilter.text_of(sample.source))
    end
  end
end
