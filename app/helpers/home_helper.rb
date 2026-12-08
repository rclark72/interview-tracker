require "zlib"

module HomeHelper
  BRAND_COLOURS = %w[#1d5fd1 #0f8a6a #7a4cc2 #b23a3a #d1452a #5c7a29 #c27c0e #33445c #8a5a2b #c2185b].freeze

  # The Company's initials on a square in a colour that stays the same for the same name.
  def brand_mark(name, size: 26)
    initials = name.split(/\s+/).map { _1[0] }.join.first(2).upcase
    colour = brand_colour(name)
    tag.span(initials, class: "mono", aria: { hidden: true },
                       style: "background:#{colour};width:#{size}px;height:#{size}px;font-size:#{(size * 0.42).round}px")
  end

  def brand_colour(name)
    BRAND_COLOURS[Zlib.crc32(name) % BRAND_COLOURS.size]
  end

  def stage_label(stage)
    stage.to_s.humanize
  end

  def interview_label(interview)
    "#{interview.kind.humanize} · #{interview.starts_at.strftime('%a %-d %b, %-I:%M %p')}"
  end

  def week_day_label(day)
    label = day.date.strftime("%a %-d")
    day.today? ? "#{label} · today" : label
  end
end
