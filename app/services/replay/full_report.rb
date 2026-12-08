module Replay
  # The Markdown report of a full replay: classification misses (missed interview mail first, then
  # passed Lookalikes), then every sample with its result.
  class FullReport
    def initialize(outcomes, dir:, run:, previous:, opportunities:)
      @outcomes = outcomes
      @previous = previous
      @opportunities = opportunities
      @dir = dir
      @run = run
    end

    def to_s
      [ heading, changes, summary,
        section("Missed interview Emails", @outcomes.select(&:missed?)),
        section("Passed Lookalikes", @outcomes.select(&:passed_lookalike?)),
        section("LLM errors", @outcomes.select(&:llm_error?)),
        extraction_misses, threads_split, opportunities, every_email ].join("\n\n") + "\n"
    end

    private

    def heading
      "# Replay with #{@run[:model]}, prompt version #{@run[:prompt_version]}\n\n" \
        "Run #{@run[:id]}: #{@outcomes.size} samples from #{@dir}, in date order."
    end

    # Emails whose result differs from the earlier run's, or that only one of the two has.
    def changes
      return "## Changes since the last run\n\nNo earlier run to compare with." unless @previous

      before = @previous["emails"].to_h { [ _1["file"], _1["result"] ] }
      after = @outcomes.to_h { [ _1.sample.file, _1.verdict ] }
      changed = (after.keys | before.keys).reject { before[_1] == after[_1] }.sort
      title = "## Changes since run #{@previous['id']}"
      return "#{title}\n\nNone." if changed.empty?

      "#{title}\n\n" + table(%w[File Before Now], changed.map { [ _1, before[_1] || "not in that run", after[_1] || "not in this run" ] })
    end

    def summary
      interview = classified.select { _1.sample.interview? }
      lookalike = classified.select { _1.sample.lookalike? }
      [
        "- LLM calls: #{@outcomes.count(&:new_call?)} new, #{@outcomes.count(&:reused?)} reused, #{@outcomes.count(&:failed?)} failed",
        tokens_line,
        cost_line,
        "- Interview Emails: #{interview.count(&:relevant?)} caught, #{interview.count(&:missed?)} missed",
        "- Lookalikes: #{lookalike.count { !_1.relevant? }} stopped, #{lookalike.count(&:relevant?)} passed",
        "- LLM errors, not classified: #{@outcomes.count(&:llm_error?)}",
        "- Sent by the owner, not classified: #{@outcomes.count(&:sent)}",
        "- Unlabelled, not scored: #{classified.count { !_1.sample.interview? && !_1.sample.lookalike? }}",
        *Scoring::FIELDS.map { |field| score_line(field) },
        "- Threads on one Opportunity: #{threads.count(&:consistent?)} of #{threads.size}"
      ].join("\n")
    end

    def answered = @outcomes.map(&:answer).compact.reject { _1[:raw_answer].nil? }

    def tokens_line
      seconds = answered.sum { _1[:duration_ms].to_i } / 1000.0
      "- Tokens: #{answered.sum { _1[:input_tokens].to_i }} in, #{answered.sum { _1[:output_tokens].to_i }} out, " \
        "#{seconds.round(1)} s answering; the run took #{(@run[:duration_ms] / 1000.0).round(1)} s"
    end

    # What every answer would cost from the model's price, and what this run spent on new calls.
    def cost_line
      price = Setting::LLM_MODELS.dig(@run[:model], :price)
      return "- Cost: unknown, #{@run[:model]} is not in the price table" unless price

      cost = ->(answers) { answers.sum { (_1[:input_tokens].to_i * price[:input] + _1[:output_tokens].to_i * price[:output]) / 1_000_000.0 } }
      "- Cost: $#{format('%.4f', cost.(answered))} for #{answered.size} answers, " \
        "$#{format('%.4f', cost.(answered.reject { _1[:reused] }))} of it new"
    end

    def checks = @checks ||= @outcomes.flat_map { Scoring.checks(_1) }
    def threads = @threads ||= Scoring.threads(@outcomes)

    def score_line(field)
      scored = checks.select { _1.field == field }
      "- #{field.capitalize}: #{scored.count(&:right)} of #{scored.size} right"
    end

    def extraction_misses
      misses = checks.reject(&:right)
      return "## Extraction misses\n\nNone." if misses.empty?

      "## Extraction misses\n\n" + table(%w[Date File Field Expected Got],
                                          misses.map { [ date(_1.outcome), _1.outcome.sample.file, _1.field, _1.expected, _1.got_text ] })
    end

    def threads_split
      split = threads.reject(&:consistent?)
      return "## Threads split\n\nNone." if split.empty?

      "## Threads split\n\n" + table(%w[Thread Landed], split.map do |thread|
        [ thread.name, thread.landings.map { |outcome, id| "#{outcome.sample.file} #{id ? "##{id}" : 'nowhere'}" }.join(", ") ]
      end)
    end

    def classified = @outcomes.reject { _1.sent || _1.llm_error? }

    def section(title, outcomes)
      return "## #{title}\n\nNone." if outcomes.empty?

      "## #{title}\n\n" + table(%w[Date File Why From Subject],
                                outcomes.map { [ date(_1), _1.sample.file, _1.why, _1.sample.from_address, _1.sample.subject ] })
    end

    def opportunities
      return "## Opportunities, not scored\n\nNone." if @opportunities.empty?

      "## Opportunities, not scored\n\n" + table(%w[Opportunity Role Stage Participants Interviews Emails], @opportunities.map do |o|
        [ "##{o[:id]} #{o[:name]}#{" via #{o[:agency]}" if o[:agency] && o[:agency] != o[:name]}", o[:role], o[:stage],
          o[:participants].join("; "), o[:interviews].join("; "), o[:files].join(", ") ]
      end)
    end

    # Cut marks an Email whose body was cut to length before the LLM saw it.
    def every_email
      "## Every Email\n\n" + table(%w[Date File Label Result Cut From Subject],
                                   @outcomes.map { [ date(_1), _1.sample.file, _1.sample.label, _1.verdict, ("cut" if _1.cut), _1.sample.from_address, _1.sample.subject ] })
    end

    def date(outcome)
      outcome.sample.sent_at&.strftime("%Y-%m-%d %H:%M") || "no date"
    end

    def table(header, rows)
      ([ header, header.map { "---" } ] + rows).map { |cells| "| #{cells.map { cell(_1) }.join(' | ')} |" }.join("\n")
    end

    def cell(value)
      value.to_s.gsub("|", "\\|").gsub(/\s+/, " ")
    end
  end
end
