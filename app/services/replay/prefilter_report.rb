module Replay
  # The Markdown report of a prefilter-only replay: missed interview mail first, then passed
  # Lookalikes, the count per rule, and every sample with its deciding rule.
  class PrefilterReport
    def initialize(rows, dir:)
      @rows = rows
      @dir = dir
    end

    def to_s
      [ heading, summary, section("Stopped interview Emails", stopped_interview),
        section("Passed Lookalikes", passed_lookalikes), by_rule, every_email ].join("\n\n") + "\n"
    end

    private

    def heading
      "# Prefilter-only replay\n\n#{@rows.size} samples from #{@dir}, in date order. No LLM calls."
    end

    def summary
      interview = decided.select { _1.sample.interview? }
      lookalike = decided.select { _1.sample.lookalike? }
      lines = [
        "- Interview Emails: #{interview.count { _1.decision.pass? }} passed, #{interview.count { _1.decision.stop? }} stopped",
        "- Lookalikes: #{lookalike.count { _1.decision.stop? }} stopped, #{lookalike.count { _1.decision.pass? }} passed",
        "- Sent by the owner, not prefiltered: #{@rows.count(&:sent?)}"
      ]
      unlabelled = decided.count { !_1.sample.interview? && !_1.sample.lookalike? }
      lines << "- Unlabelled, not counted: #{unlabelled}" if unlabelled.positive?
      lines.join("\n")
    end

    def stopped_interview = decided.select { _1.sample.interview? && _1.decision.stop? }
    def passed_lookalikes = decided.select { _1.sample.lookalike? && _1.decision.pass? }
    def decided = @rows.reject(&:sent?)

    def section(title, rows)
      return "## #{title}\n\nNone." if rows.empty?

      "## #{title}\n\n" + table(%w[Date File Rule From Subject], rows.map { [ date(_1), _1.sample.file, _1.rule, _1.sample.from_address, _1.sample.subject ] })
    end

    def by_rule
      counts = decided.group_by(&:rule).sort_by { |rule, _| rule }.map do |rule, rows|
        [ rule, rows.count { _1.sample.interview? }, rows.count { _1.sample.lookalike? } ]
      end
      "## By rule\n\n" + table(%w[Rule Interview Lookalike], counts)
    end

    def every_email
      "## Every Email\n\n" + table(%w[Date File Label Verdict Rule From Subject],
                                   @rows.map { [ date(_1), _1.sample.file, _1.sample.label, _1.verdict, _1.rule, _1.sample.from_address, _1.sample.subject ] })
    end

    def date(row)
      row.sample.sent_at&.strftime("%Y-%m-%d %H:%M") || "no date"
    end

    def table(header, rows)
      ([ header, header.map { "---" } ] + rows).map { |cells| "| #{cells.map { cell(_1) }.join(' | ')} |" }.join("\n")
    end

    def cell(value)
      value.to_s.gsub("|", "\\|").gsub(/\s+/, " ")
    end
  end
end
