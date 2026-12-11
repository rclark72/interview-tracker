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

  # An Automatic merge's Flag. One about an Opportunity (Merge#opportunity) shows on that
  # Opportunity's page, so it names only the other; any other shows on no page, so it names both.
  def merged_flag_change(merge)
    kind = merge.kept.model_name.human.titleize
    return "Merged with #{merge_label(merge.other)}, which was the same #{kind}" if merge.opportunity

    "#{merge_label(merge.other)} merged into #{merge_label(merge.kept)}, which was the same #{kind}"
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
