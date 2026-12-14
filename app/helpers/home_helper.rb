require "zlib"

module HomeHelper
  BRAND_COLOURS = %w[#1d5fd1 #0f8a6a #7a4cc2 #b23a3a #d1452a #5c7a29 #c27c0e #33445c #8a5a2b #c2185b].freeze

  # The Company's logo from Brandfetch, for its profile's website or else its email domain, when
  # a client ID is saved, over its initials on a square in its brand colour. The initials show when the logo
  # can't load. Without a profile the colour stays the same for the same name.
  def brand_mark(name, size: 26, company: nil)
    initials = name.split(/\s+/).map { _1[0] }.join.first(2).upcase
    style = "background:#{brand_colour(name, company:)};width:#{size}px;height:#{size}px;font-size:#{(size * 0.42).round}px"
    url = logo_url(company)
    return tag.span(initials, class: "mono", aria: { hidden: true }, style:) unless url

    tag.span(class: "mono has-logo", aria: { hidden: true }, style:, data: { controller: "logo" }) do
      safe_join([ tag.span(initials),
                  image_tag(url, alt: "", loading: "lazy", referrerpolicy: "origin",
                                 data: { logo_target: "image", action: "error->logo#fallback" }) ])
    end
  end

  # The Company profile's brand colour, else one picked from the name.
  def brand_colour(name, company: nil)
    profile_colour(company) || BRAND_COLOURS[Zlib.crc32(name) % BRAND_COLOURS.size]
  end

  def logo_url(company)
    domain = company && (company.profile&.logo_domain || company.domain_names.first)
    client_id = brandfetch_client_id
    Brandfetch.logo_url(domain, client_id) if domain && client_id
  end

  def stage_label(stage)
    stage.to_s.humanize
  end

  def interview_label(interview)
    "#{interview.kind.humanize} · #{interview.starts_at.strftime('%a %-d %b, %-I:%M %p')}"
  end

  def follow_up_overdue?(follow_up)
    follow_up.due_on.present? && follow_up.due_on < Date.current
  end

  # A card's next Follow-up: what the owner owes, and when, or that it is overdue.
  def follow_up_label(follow_up)
    due = follow_up_overdue?(follow_up) ? "overdue" : follow_up.due_on&.strftime("%a %-d %b")
    [ "You: #{follow_up.what}", due ].compact.join(" · ")
  end

  # Waiting on them, with the Quiet period counting down (release one spec, section 11).
  def waiting_label(countdown)
    return "Waiting on them" unless countdown

    "Waiting on them · quiet since #{countdown.quiet_since.strftime('%-d %b')}, " \
      "Ghosted on #{countdown.ghosted_on.strftime('%-d %b')}"
  end

  def week_day_label(day)
    label = day.date.strftime("%a %-d")
    day.today? ? "#{label} · today" : label
  end

  private

  def profile_colour(company)
    company&.profile&.brand_colour
  end

  def brandfetch_client_id
    return @brandfetch_client_id if defined?(@brandfetch_client_id)

    @brandfetch_client_id = Setting.current.brandfetch_client_id.presence
  end
end
