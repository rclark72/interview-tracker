module OpportunitiesHelper
  FIELD_LABELS = {
    "role_title" => "Title", "role_level" => "Level", "role_location" => "Location", "role_remote" => "Remote",
    "role_employment_type" => "Employment type", "role_compensation" => "Compensation",
    "role_posting_url" => "Posting link", "role_other_details" => "Other details", "offer_note" => "Offer note",
    "notes" => "Notes", "employer" => "Works for", "profile" => "LinkedIn profile"
  }.freeze
  LONG_FIELDS = %w[role_other_details offer_note].freeze
  MESSAGE_URL = %r{https?://[^\s<>"]+}i
  SHORT_URL_LENGTH = 40

  # Title, level, remote and compensation, as far as they're known.
  def role_summary(opportunity)
    parts = [ opportunity.role_title.presence || "Role not known yet", opportunity.role_level,
              opportunity.role_remote, opportunity.role_compensation ]
    parts.compact_blank.join(" · ")
  end

  def interview_title(interview)
    time = interview_time(interview.starts_at) if interview.starts_at
    [ interview.kind.humanize, interview.status, time ].compact.join(" · ")
  end

  # Where a Follow-up came from: the Email that asked (a link to it among the Conversations), the
  # Interview it is for, or the owner.
  def follow_up_source(follow_up)
    if follow_up.from_email? && follow_up.email
      safe_join([ "from ", link_to(follow_up.email.subject.presence || "(no subject)", "##{dom_id(follow_up.email)}") ])
    elsif follow_up.from_interview? && follow_up.interview
      "for #{interview_title(follow_up.interview)}"
    else
      "added by you"
    end
  end

  # A Follow-up's due date as the owner reads it: "due Thu 10 Dec".
  def follow_up_due(date) = "due #{date.strftime("%a %-d %b")}"

  # When an Interview is, or was, as the owner reads it: "Wed 9 Dec, 1:00 PM".
  def interview_time(time)
    time.in_time_zone.strftime("%a %-d %b, %-I:%M %p")
  end

  # Up to two letters standing in for a Contact's photo: from their name, or their address without one.
  def contact_initials(contact) = initials_of(contact.display_name)

  # An Interviewer brief's bullets (contact profiles spec, section 7): one based on a web finding
  # links its source, by its site's name.
  def brief_bullets(items)
    tag.ul do
      safe_join(items.map do |item|
        url = item["url"]
        source = link_to("#{source_site(url)} ↗", url, class: "mute", target: "_blank", rel: "noopener noreferrer") if url
        tag.li(safe_join([ item["text"], source ].compact, " "))
      end)
    end
  end

  def source_site(url)
    URI.parse(url).host || url
  rescue URI::InvalidURIError
    url
  end

  # What a page that shows contacts' Contact profiles works out once: whether an Apify key is saved,
  # as without one only Contact profiles already in show, with no way to look them up again or find
  # anyone (contact profiles spec, sections 9 and 10); whether it is failing, said on the profile;
  # the ids of those of contacts that can be searched for (LinkedinLookup.eligible_ids); and the ids
  # of those that can be looked up again (LinkedinLookup.look_up_again?).
  def linkedin_for(contacts)
    key = ApifyKey.new
    key_saved = key.saved?
    { key_saved:, key_failing: key_saved && key.failing?,
      eligible_ids: key_saved ? LinkedinLookup.eligible_ids(contacts) : Set.new,
      look_up_again_ids: key_saved ? contacts.reject { LinkedinLookup.never?(_1) }.to_set(&:id) : Set.new }
  end

  # A person's status line on the Interview row or in the People list (contact profiles spec,
  # section 10): their headline once their Contact profile is in. Until then, where finding them on
  # LinkedIn stands, when it is searching, has Possible matches, has no name to search for or found
  # no one; blank otherwise, as the matching under them says it. matching: whether the matching
  # shows for them (eligible, with no profile or one LinkedIn has none at).
  def linkedin_status_line(contact, profile, matching:)
    return profile.headline if profile&.shows_facts?
    return unless matching

    case contact.linkedin_matching_state
    when :searching then "Looking for them on LinkedIn…"
    when :matches then possible_matches_line(contact)
    when :email_only then "No name yet, so no search"
    when :no_one_found, :none_of_these then "Not found on LinkedIn"
    end
  end

  def possible_matches_line(contact)
    matches = contact.possible_matches.size
    if contact.linkedin_search.name_only? then "#{pluralize(matches, "Possible match")}, by name only"
    elsif matches == 1 then "1 Possible match: is it #{contact.first_name}?"
    else "#{matches} Possible matches: is one of them #{contact.first_name}?"
    end
  end

  # Other Opportunities at the same Company, or via the same Agency.
  def related_opportunities(opportunity)
    scope = Opportunity.unmerged.where.not(id: opportunity.id)
    scope = if opportunity.company_id then scope.where(company_id: opportunity.company_id)
    elsif opportunity.agency_id then scope.where(agency_id: opportunity.agency_id)
    else scope.none
    end
    scope.order(:created_at)
  end

  # Who sent a message in a Conversation, as the owner reads it.
  def message_sender(email)
    return "You" if email.sent?

    email.from_name.presence || email.from_address
  end

  # The quiet tag on a message that isn't about this Opportunity, or nil when it is (or is the
  # owner's own).
  def message_tag(message, relation)
    case relation
    when :lookalike then "Lookalike"
    when :elsewhere then "about #{message.others.map(&:display_name).to_sentence}"
    when :filtered then "Filtered"
    when :unchecked then "Not checked yet" if message.email.unprocessed?
    end
  end

  # Whether a message's subject says more than its Conversation's, beyond "Re:" or "Fwd:".
  def new_subject?(email, conversation)
    bare = ->(subject) { subject.to_s.sub(/\A(\s*(re|fwd?|fw|aw|sv)\s*:\s*)+/i, "").strip.downcase }
    bare.(email.subject) != bare.(conversation.subject)
  end

  # A message's plain text with each web address turned into a link, shown short: host and path,
  # cut to SHORT_URL_LENGTH, with "…" where anything is left out. The link keeps the whole address.
  def message_text(text)
    parts = []
    rest = text.to_s
    while (match = MESSAGE_URL.match(rest))
      url = trim_url(match[0])
      parts << match.pre_match << link_to(short_url(url), url, title: url, target: "_blank", rel: "noopener noreferrer")
      rest = rest[(match.begin(0) + url.length)..]
    end
    safe_join(parts << rest)
  end

  def short_url(url)
    uri = URI.parse(url)
    return url.truncate(SHORT_URL_LENGTH, omission: "…") if uri.host.blank?

    shown = uri.host.delete_prefix("www.") + uri.path.chomp("/")
    return shown.truncate(SHORT_URL_LENGTH, omission: "…") if shown.length > SHORT_URL_LENGTH

    uri.query.present? || uri.fragment.present? ? "#{shown}…" : shown
  rescue URI::Error
    url.truncate(SHORT_URL_LENGTH, omission: "…")
  end

  def field_label(field)
    FIELD_LABELS.fetch(field.to_s) { field.to_s.humanize }
  end

  def field_display(opportunity, field)
    value_display(field, opportunity.public_send(field))
  end

  # A field's value as the owner reads it; a record by its name.
  def value_display(field, value)
    return tag.span("empty", class: "empty") if value.blank?

    case field.to_s
    when "role_employment_type" then value.humanize
    when "stage" then stage_label(value)
    when "profile" then [ value.name, "linkedin.com/in/#{value.slug}" ].compact.join(" · ")
    else value.respond_to?(:name) ? value.name : value
    end
  end

  # The input shown when a field is clicked: a select for employment type, a text area for long
  # text, else a one-line input.
  def field_input(opportunity, field)
    id = "value_#{field}"
    value = opportunity.public_send(field)
    if field.to_s == "role_employment_type"
      options = Opportunity::EMPLOYMENT_TYPES.values.map { [ _1.humanize, _1 ] }
      select_tag :value, options_for_select(options, value), include_blank: true, id:
    elsif LONG_FIELDS.include?(field.to_s)
      text_area_tag :value, value, id:, rows: 3
    else
      text_field_tag :value, value, id:
    end
  end

  private

  # A URL found in text, less the punctuation that ends its sentence or closes a bracket it sits in.
  def trim_url(url)
    loop do
      if url.match?(/[.,;:!?'*]\z/) || (url.end_with?(")") && url.count(")") > url.count("(")) ||
         (url.end_with?("]") && url.count("]") > url.count("["))
        url = url[0..-2]
      else
        return url
      end
    end
  end
end
