module Replay
  # The Markdown report of a full replay: classification misses (missed interview mail first, then
  # passed Lookalikes), then every sample with its result.
  class FullReport
    def initialize(outcomes, dir:, model:)
      @outcomes = outcomes
      @dir = dir
      @model = model
    end

    def to_s
      [ heading, summary,
        section("Missed interview Emails", @outcomes.select(&:missed?)),
        section("Passed Lookalikes", @outcomes.select(&:passed_lookalike?)),
        extraction_misses, threads_split, every_email ].join("\n\n") + "\n"
    end

    private

    def heading
      "# Replay with #{@model}, prompt version #{Extraction::Prompt::VERSION}\n\n" \
        "#{@outcomes.size} samples from #{@dir}, in date order."
    end

    def summary
      interview = classified.select { _1.sample.interview? }
      lookalike = classified.select { _1.sample.lookalike? }
      [
        "- Interview Emails: #{interview.count(&:relevant?)} caught, #{interview.count(&:missed?)} missed",
        "- Lookalikes: #{lookalike.count { !_1.relevant? }} stopped, #{lookalike.count(&:relevant?)} passed",
        "- Sent by the owner, not classified: #{@outcomes.count(&:sent)}",
        *Scoring::FIELDS.map { |field| score_line(field) },
        "- Threads on one Opportunity: #{threads.count(&:consistent?)} of #{threads.size}"
      ].join("\n")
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

    def classified = @outcomes.reject(&:sent)

    def section(title, outcomes)
      return "## #{title}\n\nNone." if outcomes.empty?

      "## #{title}\n\n" + table(%w[Date File Why From Subject],
                                outcomes.map { [ date(_1), _1.sample.file, _1.why, _1.sample.from_address, _1.sample.subject ] })
    end

    def every_email
      "## Every Email\n\n" + table(%w[Date File Label Result From Subject],
                                   @outcomes.map { [ date(_1), _1.sample.file, _1.sample.label, _1.verdict, _1.sample.from_address, _1.sample.subject ] })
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
