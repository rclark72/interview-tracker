module Replay
  # `bin/rails replay`: the app's real prefilter and EmailProcessing over the samples, in date
  # order, against whatever database is connected. The command connects an empty throwaway one
  # first (Replay::ThrowawayDatabase), so earlier Emails create the Opportunities later ones must
  # match, and the real database is never written.
  #
  # Time is the samples' own: before each sample, and once after the last, the Follow-up rules and
  # the Quiet period run as of that sample's date (EmailProcessing#tick). The set's Inboxes count
  # as backfilled just before the first sample, so every sample is handled as mail arriving live.
  #
  # Each sample becomes an Email in an Inbox of the owner's. Incoming ones go through the
  # Prefilter; those it passes are processed: prepared, sent to the LLM and applied. The owner's own
  # messages are stored with their text, so thread summaries can quote them, and processed: each
  # gets the narrow sent-mail call for every Opportunity with an open Deadline it may close.
  #
  # The synthetic Emails, when given, are replayed from their own empty database, as the owner's
  # samples are, so neither set's Opportunities are candidates for the other's Emails: they are
  # replayed first and rolled back. They are scored apart and saved in the same run, marked
  # synthetic.
  class FullRun
    # An Opportunity an Email landed on, read straight after the Email was applied.
    Landing = Data.define(:id, :company, :role, :stage) do
      def to_s = "##{id} #{[ company || '-', role || '-', stage ].join(', ')}"
    end

    # What extraction made of one Opportunity, shown for the owner to eyeball, not scored.
    Shown = Data.define(:id, :name, :agency, :role, :stage, :stage_changes, :participants, :interviews, :follow_ups,
                        :files) do
      def title
        via = " via #{agency}" if agency && agency != name
        "##{id} #{name}#{via}"
      end
    end

    # One set of samples replayed from an empty database: what happened to each, and what
    # extraction made.
    Replayed = Data.define(:samples, :outcomes, :opportunities) do
      def dir = samples.shown_dir

      # This set's lines in the saved run.
      def results = outcomes.map { _1.result(synthetic: samples.synthetic?) }
    end

    # What happened to one sample, read straight after it was applied. landed holds Landings;
    # answer is the AnswerRecord of its main LLM call, or nil when none was made; sent_mail_answers
    # are those of the sent-mail calls for one of the owner's own.
    Outcome = Data.define(:sample, :sent, :prefilter_rule, :filtered, :relevant, :reason, :error, :cut,
                          :landed, :answer, :sent_mail_answers) do
      # Incoming mail the owner labelled interview: what classification must catch and extraction is scored on.
      def incoming_interview? = sample.interview? && !sent

      # The LLM call failed or its answer was refused, so the Email was not classified.
      def llm_error? = !sent && !filtered && relevant.nil?
      def llm_classified? = !sent && !filtered && !relevant.nil?
      def relevant? = relevant == true
      def missed? = incoming_interview? && !relevant? && !llm_error?
      def passed_lookalike? = sample.lookalike? && relevant?

      # One line for this sample's result, compared between runs.
      def verdict
        return "sent" if sent
        return "filtered (#{prefilter_rule})" if filtered
        return "error: #{error.lines.first.strip}" if llm_error?
        return "lookalike" unless relevant

        "relevant: #{landed.join('; ')}"
      end

      def reused? = answer&.reused == true
      def failed? = answer&.failed? == true
      def new_call? = !answer.nil? && !reused? && !failed?

      # Every LLM call made for it.
      def answers = [ answer, *sent_mail_answers ].compact

      def result(synthetic:)
        RunRecord::Result.new(file: sample.file, label: sample.label, synthetic:, result: verdict, cut:, answer:,
                              sent_mail_answers:)
      end

      # Why it wasn't counted as interview mail.
      def why
        return "prefilter: #{prefilter_rule}" if filtered
        return error.to_s if llm_error?

        reason.to_s
      end
    end

    # samples: the owner's Samples. synthetic: the SyntheticSamples, or nil to replay the owner's
    # samples alone. since: the saved run to compare with, by id or the start of one; else the latest.
    def initialize(samples, llm:, synthetic: nil, fresh: false, since: nil, out: $stdout)
      @samples = samples
      @synthetic = synthetic
      @runs = Runs.new(samples.dir)
      @previous = since ? @runs.find(since) : @runs.latest
      @answers = Answers.new(llm, saved: @runs.answers, fresh:)
      @out = out
    end

    def run
      raise Error, "Replay needs an empty database, and this one holds Emails." if Email.exists?

      started_at = Time.current
      clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      synthetic = @synthetic && rolled_back { SetReplay.new(@synthetic, answers: @answers).call }
      samples = SetReplay.new(@samples, answers: @answers).call
      run = RunRecord.new(
        id: @runs.new_id(started_at, @answers.model), model: @answers.model, provider: @answers.provider,
        prompt_version: Extraction::Prompt::VERSION, preparer_version: EmailPreparer::VERSION,
        started_at: started_at.iso8601(3), duration_ms: elapsed_ms(clock),
        emails: [ samples, synthetic ].compact.flat_map(&:results)
      )
      report = FullReport.new(samples, synthetic:, run:, previous: @previous).to_s
      @runs.save(run, report)
      @out.puts report
      0
    end

    private

    # Runs the block in a transaction and rolls it back, ids included: see SetReplay#check_ids.
    def rolled_back
      result = nil
      ApplicationRecord.transaction(requires_new: true) do
        result = yield
        raise ActiveRecord::Rollback
      end
      result
    end

    def elapsed_ms(clock) = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - clock) * 1000).round

    # One set of samples replayed into the connected database: each sample stored as an Email in an
    # Inbox holding the set's owner addresses, then classified and applied. Holds the set's own
    # Inboxes and the sample file of each Email it stored.
    class SetReplay
      def initialize(samples, answers:)
        @samples = samples
        @answers = answers
        @processing = EmailProcessing.new(calls: answers)
        @inboxes = {}
        @files = {}
      end

      def call
        outcomes = @samples.each_with_index.map { |sample, index| replay(sample, index) }
        @processing.tick(now: @last_at) if @last_at
        shown = opportunities
        check_ids(shown)
        Replayed.new(samples: @samples, outcomes:, opportunities: shown)
      end

      private

      # The Follow-up rules and the Quiet period catch up to the sample's date first, as the app's
      # poll runs them before it extracts what it just read.
      def replay(sample, index)
        @first_at ||= sample_date(sample)
        @last_at = sample_date(sample)
        @processing.tick(now: @last_at)
        email = store(sample, index)
        if email.sent?
          @processing.process(email, now: @last_at)
          return outcome(sample, email, sent: true, sent_mail_answers: @answers.take_records(email))
        end

        decision = Prefilter.decide(email, content: sample.known_content)
        Prefilter.record(email, decision)
        return outcome(sample, email) if decision.stop?

        landed = @processing.process(email, now: @last_at).landed
        outcome(sample, email.reload, answer: @answers.take_records(email).first, landed:)
      end

      def outcome(sample, email, sent: false, answer: nil, landed: [], sent_mail_answers: [])
        Outcome.new(sample:, sent:, prefilter_rule: email.prefilter_rule, filtered: email.filtered?,
                    relevant: email.checked? ? email.relevant : nil, reason: email.relevance_reason,
                    error: answer&.error, cut: email.prepared_text_cut?, landed: landed.map { landing(_1) }, answer:,
                    sent_mail_answers:)
      end

      def sample_date(sample) = sample.headers.date || Time.current

      # Reused answers name Opportunities by id, as numbered from an empty database: the set's first
      # Opportunity is #1. Each set is replayed from an empty database, the synthetic one inside a
      # transaction that is rolled back; SQLite then gives ids from 1 again, as its id counter
      # (sqlite_sequence) is rolled back with it. A database that numbers them otherwise would let
      # reused answers match the wrong Opportunity, so it is refused.
      def check_ids(shown)
        return if shown.empty? || shown.first.id == 1

        raise Error, "Replay needs Opportunity ids to start at 1 for each set of samples, as reused answers " \
                     "name them, but #{@samples.dir} started at #{shown.first.id}."
      end

      # What extraction made, for the owner to eyeball: Participants and Interviews have no labels.
      def opportunities
        Opportunity.includes(:company, :agency, :emails, :stage_changes, :follow_ups, participants: :contact,
                                                                                    interviews: :contacts).order(:id).map do |opportunity|
          Shown.new(
            id: opportunity.id, name: opportunity.display_name, agency: opportunity.agency&.name,
            role: opportunity.role_title, stage: opportunity.stage,
            stage_changes: opportunity.stage_changes.sort_by(&:id).map { stage_change_text(_1) },
            participants: opportunity.participants.map { "#{_1.contact.display_name} (#{_1.part})" },
            interviews: opportunity.interviews_in_order.map { interview_text(_1) },
            follow_ups: opportunity.follow_ups.sort_by(&:id).map { follow_up_text(_1) },
            files: opportunity.emails.sort_by(&:sent_at).map { @files[_1.id] }
          )
        end
      end

      def stage_change_text(change)
        "#{change.to_stage} #{change.changed_at.to_date.iso8601} (#{change.cause.to_s.humanize(capitalize: false)})"
      end

      def follow_up_text(follow_up)
        state = follow_up.open? ? "open" : "#{follow_up.state.humanize(capitalize: false)}, #{follow_up.closed_reason.humanize(capitalize: false)}"
        "#{follow_up.kind.humanize} due #{follow_up.due_on&.iso8601 || '-'}, #{state}"
      end

      def interview_text(interview)
        [ interview.kind, interview.status, interview.local_starts_at&.iso8601,
          interview.contacts.map(&:display_name).join(" and ").presence ].compact.join(", ")
      end

      def landing(opportunity)
        opportunity.reload
        Landing.new(id: opportunity.id, company: opportunity.company_name, role: opportunity.role_title, stage: opportunity.stage)
      end

      def store(sample, index)
        headers = sample.headers
        from = headers.from
        inbox = inbox_for(sample.inbox)
        sent = @samples.owner_addresses.include?(ContactAddress.normalize(from[:address]))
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
        @inboxes[provider] ||= begin
          unused = @samples.owner_addresses - Inbox.pluck(:address)
          Inbox.create!(provider:, address: unused.first || "owner-#{provider}@replay.invalid",
                        backfilled_at: @first_at - 1.second)
        end
      end
    end
  end
end
