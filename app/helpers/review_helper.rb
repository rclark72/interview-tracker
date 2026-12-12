# Words for the Review list's items.
module ReviewHelper
  FLAG_REASONS = {
    "low_confidence" => "low confidence",
    "new_company" => "a Company not seen before",
    "new_agency" => "an Agency not seen before",
    "several_candidates" => "more than one Opportunity could match",
    "offer_or_final_stage" => "an Offer or a final Stage",
    "quiet_period" => "the Quiet period ran out",
    "profile_by_name" => "looked up by name only",
    "profile_website_mismatch" => "website isn't one of its email domains",
    "automatic_merge" => "merged automatically",
    "renamed_to_taken_name" => "renamed to another's name",
    "same_interview" => "looked like the same Interview"
  }.freeze

  # What the Email changed, in a line.
  def flag_change(flag)
    case flag.change_kind
    when "stage"
      if flag.before_value
        "Stage moved from #{stage_label(flag.before_value)} to #{stage_label(flag.after_value)}"
      else
        "Started at #{stage_label(flag.after_value)}"
      end
    when "field" then "#{field_label(flag.field_name)} set to “#{flag.after_value}”"
    when "matched"
      flag.record.is_a?(Interview) ? "#{flag.record.kind.humanize} interview updated from the Email" : "Email linked to this Opportunity"
    when "created"
      case flag.record
      when Opportunity then "New Opportunity started"
      when Interview then "New #{flag.record.kind.humanize} interview added"
      else "New #{flag.record_type} added: #{flag.record.name}"
      end
    when "merged" then merged_flag_change(flag.record)
    when "folded" then "A proposed interview was folded into this #{flag.record.kind.humanize} interview"
    when "profile" then "Company profile for #{flag.record.name} found at #{flag.after_value}"
    end
  end

  # Two Opportunities by their labels; two Contacts by the one merged away; two Companies or Agencies
  # by name, the one merged away first.
  def merged_flag_change(merge)
    return "Merged with #{opportunity_label(merge.other)}, which was the same Opportunity" if merge.of_opportunities?
    return "Merged with #{merged_with_label(merge)}, who was the same Contact" if merge.kept.is_a?(Contact)

    "Merged #{merge_label(merge.other)} into #{merge_label(merge.kept)}"
  end

  def flag_reason(flag)
    FLAG_REASONS.fetch(flag.reason)
  end

  def opportunity_label(opportunity)
    [ opportunity.display_name, opportunity.role_title.presence ].compact.join(" · ")
  end

  # The source Email, linked to where it sits in the Opportunity's timeline.
  def source_email_link(email, opportunity)
    subject = email.subject.presence || "(no subject)"
    return tag.span(subject) unless opportunity

    link_to subject, opportunity_path(opportunity, anchor: dom_id(email))
  end
end
