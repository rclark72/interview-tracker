require "zlib"

module HomeHelper
  # Stand-in branding until web enrichment: a colour picked from the name, so it never changes.
  ORG_COLOURS = %w[#1d5fd1 #0f8a6a #7a4cc2 #b23a3a #d1452a #5c7a29 #c27c0e #2f6f8f #8a5a2b #c2347a].freeze
  NO_ORG_COLOUR = "#6b7c86"

  STAGE_LABELS = Stage::ALL.index_with(&:humanize).freeze
  INTERVIEW_KINDS = { "phone_screen" => "Phone screen", "technical" => "Technical", "onsite" => "Onsite",
                      "other" => "Interview" }.freeze

  def org_name(opportunity)
    opportunity.company&.name || opportunity.agency&.name
  end

  def org_colour(name)
    name.present? ? ORG_COLOURS[Zlib.crc32(name) % ORG_COLOURS.size] : NO_ORG_COLOUR
  end

  def org_initials(name)
    return "?" if name.blank?

    name.split.map { _1[0] }.join.first(2).upcase
  end

  def org_monogram(opportunity, size: 26)
    name = org_name(opportunity)
    tag.span(org_initials(name), class: "mono", aria: { hidden: true },
             style: "background:#{org_colour(name)};--size:#{size}px")
  end

  def stage_label(stage)
    STAGE_LABELS.fetch(stage.to_s)
  end

  def column_label(column)
    column == HomePage::CLOSED ? "Closed" : stage_label(column)
  end

  def interview_kind(interview)
    INTERVIEW_KINDS.fetch(interview.kind)
  end

  # In the owner's zone, which is the zone the week strip is drawn in.
  def interview_time(interview)
    l(interview.starts_at.in_time_zone, format: "%-l:%M %p").strip
  end

  def interview_when(interview)
    at = interview.starts_at.in_time_zone
    day = at.to_date == Date.current ? "Today" : l(at, format: "%a %-d %b")
    "#{day}, #{interview_time(interview)}"
  end
end
