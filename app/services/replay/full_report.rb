module Replay
  # The Markdown report of a full replay: changes since an earlier run, then the owner's samples
  # and, apart, the synthetic Emails, each with its counts, classification misses (missed
  # interview mail first, then passed Lookalikes, then LLM errors), extraction misses, the
  # Opportunities made with their Stage changes and Follow-ups, and every sample with its result.
  class FullReport
    include Markdown

    REUSED_IDS = "- Reused answers name Opportunities by the ids of the run that saved them. If earlier Emails " \
                 "now make different Opportunities, a reused answer can match the wrong one; --fresh calls again.".freeze

    # samples and synthetic: the owner's samples and the synthetic Emails, as FullRun::Replayed,
    # synthetic nil when none were replayed. run: this run's RunRecord; previous: the RunRecord to
    # compare with, or nil.
    def initialize(samples, synthetic:, run:, previous:)
      @samples = samples
      @synthetic = synthetic
      @previous = previous
      @run = run
    end

    def to_s
      parts = [ heading, changes, *Part.new(@samples, run: @run, run_took: true).sections ]
      parts += [ synthetic_heading, *Part.new(@synthetic, run: @run, prefix: "Synthetic: ").sections ] if @synthetic
      parts.join("\n\n") + "\n"
    end

    private

    def heading
      "# Replay with #{@run.model}, prompt version #{@run.prompt_version}\n\n" \
        "Run #{@run.id}: #{@samples.outcomes.size} samples from #{@samples.dir}, in date order."
    end

    def synthetic_heading
      "# Synthetic Emails\n\n#{@synthetic.outcomes.size} made-up Emails from #{@synthetic.dir}, " \
        "replayed from their own empty database and scored apart from the samples above."
    end

    # Emails whose result differs from the earlier run's, or that only one of the two has, with
    # synthetic ones marked.
    def changes
      return section("Changes since the last run", "No earlier run to compare with.") unless @previous

      before = @previous.emails.index_by(&:file)
      after = @run.emails.index_by(&:file)
      changed = (after.keys | before.keys).reject { before[_1]&.result == after[_1]&.result }.sort
      rows = changed.map do |file|
        synthetic = (after[file] || before[file]).synthetic
        [ file, ("synthetic" if synthetic), before[file]&.result || "not in that run", after[file]&.result || "not in this run" ]
      end
      section("Changes since run #{@previous.id}", table(%w[File Synthetic Before Now], rows))
    end

    # The scored sections for one set of samples, their titles starting with prefix. run_took adds
    # how long the whole run took, synthetic Emails included, to the tokens line: given for the
    # owner's samples only, where it was before there were synthetic Emails.
    class Part
      include Markdown

      def initialize(replayed, run:, prefix: "", run_took: false)
        @outcomes = replayed.outcomes
        @opportunities = replayed.opportunities
        @run = run
        @prefix = prefix
        @run_took = run_took
      end

      def sections
        [ summary,
          outcome_section("Missed interview Emails", @outcomes.select(&:missed?)),
          outcome_section("Passed Lookalikes", @outcomes.select(&:passed_lookalike?)),
          outcome_section("LLM errors", @outcomes.select(&:llm_error?)),
          extraction_misses, threads_split, opportunities, every_email ]
      end

      private

      def section(title, body) = super("#{@prefix}#{title}", body)

      def summary
        interview = classified.select { _1.sample.interview? }
        lookalike = classified.select { _1.sample.lookalike? }
        [
          "- LLM calls: #{calls.count { !_1.reused && !_1.failed? }} new, #{calls.count(&:reused)} reused, " \
          "#{calls.count(&:failed?)} failed, #{calls.count(&:sent_mail?)} of them on sent mail",
          (REUSED_IDS if @outcomes.any?(&:reused?)),
          tokens_line,
          cost_line,
          "- Interview Emails: #{interview.count(&:relevant?)} caught, #{interview.count(&:missed?)} missed",
          "- Lookalikes: #{lookalike.count { !_1.relevant? }} stopped, #{lookalike.count(&:relevant?)} passed",
          "- LLM errors, not classified: #{@outcomes.count(&:llm_error?)}",
          "- Sent by the owner, not classified: #{@outcomes.count(&:sent)}",
          "- Unlabelled, not scored: #{classified.count { !_1.sample.interview? && !_1.sample.lookalike? }}",
          *Scoring::FIELDS.map { |field| score_line(field) },
          "- Threads on one Opportunity: #{threads.count(&:consistent?)} of #{threads.size}"
        ].compact.join("\n")
      end

      # Every LLM call, the sent-mail ones included.
      def calls = @outcomes.flat_map(&:answers)

      # Answers that came back from the LLM, now or in the run that saved them.
      def answered = calls.reject(&:failed?)

      def tokens_line
        seconds = answered.sum { _1.duration_ms.to_i } / 1000.0
        in_tokens = answered.sum { _1.input_tokens.to_i }
        out_tokens = answered.sum { _1.output_tokens.to_i }
        took = "; the run took #{(@run.duration_ms / 1000.0).round(1)} s" if @run_took
        "- Tokens: #{in_tokens} in, #{out_tokens} out, #{seconds.round(1)} s answering#{took}"
      end

      # What every answer would cost from the model's price, and what this run spent on new calls.
      def cost_line
        price = Setting::LLM_MODELS.dig(@run.model, :price)
        return "- Cost: unknown, #{@run.model} is not in the price table" unless price

        total = answered.sum { _1.cost(price) }
        new_spend = answered.reject(&:reused).sum { _1.cost(price) }
        "- Cost: $#{dollars(total)} for #{answered.size} answers, $#{dollars(new_spend)} of it new"
      end

      def dollars(amount) = format("%.4f", amount)

      def checks = @checks ||= @outcomes.flat_map { Scoring.checks(_1) }
      def threads = @threads ||= Scoring.threads(@outcomes)

      def score_line(field)
        scored = checks.select { _1.field == field }
        "- #{field.capitalize}: #{scored.count(&:right)} of #{scored.size} right"
      end

      def extraction_misses
        rows = checks.reject(&:right).map do |check|
          [ date(check.outcome.sample), check.outcome.sample.file, check.field, check.expected, check.got_text ]
        end
        section("Extraction misses", table(%w[Date File Field Expected Got], rows))
      end

      def threads_split
        rows = threads.reject(&:consistent?).map do |thread|
          landed = thread.landings.map { |outcome, id| "#{outcome.sample.file} #{id ? "##{id}" : 'nowhere'}" }
          [ thread.name, landed.join(", ") ]
        end
        section("Threads split", table(%w[Thread Landed], rows))
      end

      # Classified by the Prefilter or the LLM: not the owner's own, and not lost to an LLM error.
      def classified = @outcomes.reject { _1.sent || _1.llm_error? }

      def outcome_section(title, outcomes)
        rows = outcomes.map { [ date(_1.sample), _1.sample.file, _1.why, _1.sample.from_address, _1.sample.subject ] }
        section(title, table(%w[Date File Why From Subject], rows))
      end

      def opportunities
        rows = @opportunities.map do |shown|
          [ shown.title, shown.role, shown.stage, shown.stage_changes.join("; "), shown.participants.join("; "),
            shown.interviews.join("; "), shown.follow_ups.join("; "), shown.files.join(", ") ]
        end
        section("Opportunities, not scored",
                table([ "Opportunity", "Role", "Stage", "Stage changes", "Participants", "Interviews", "Follow-ups", "Emails" ], rows))
      end

      # Cut marks an Email whose body was cut to length before the LLM saw it.
      def every_email
        rows = @outcomes.map do |outcome|
          sample = outcome.sample
          [ date(sample), sample.file, sample.label, outcome.verdict, ("cut" if outcome.cut), sample.from_address, sample.subject ]
        end
        section("Every Email", table(%w[Date File Label Result Cut From Subject], rows))
      end
    end
  end
end
