module Replay
  # The pieces both replay reports are made of: sections holding tables, or "None." when empty.
  module Markdown
    private

    def section(title, body) = "## #{title}\n\n#{body.presence || 'None.'}"

    # Nil when there are no rows, so the section says "None.".
    def table(header, rows)
      return if rows.empty?

      ([ header, header.map { "---" } ] + rows).map { |cells| "| #{cells.map { cell(_1) }.join(' | ')} |" }.join("\n")
    end

    def date(sample) = sample.sent_at&.strftime("%Y-%m-%d %H:%M") || "no date"

    def cell(value) = value.to_s.gsub("|", "\\|").gsub(/\s+/, " ")
  end
end
