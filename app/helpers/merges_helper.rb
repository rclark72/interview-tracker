# Words for the hand merge picker.
module MergesHelper
  MERGE_FIELD_LABELS = { "employer" => "Works for", "prep_notes" => "Prep notes" }.freeze

  def merge_label(record)
    case record
    when Opportunity then opportunity_label(record)
    when Company then record.name
    when Contact then [ record.display_name, *record.addresses.map(&:address) ].uniq.join(" · ")
    end
  end

  def merge_field_label(field)
    MERGE_FIELD_LABELS.fetch(field) { field_label(field) }
  end

  def merge_value(field, value)
    return tag.span("empty", class: "empty") if value.blank?

    case field
    when "stage" then stage_label(value)
    when "role_employment_type" then value.humanize
    else value.respond_to?(:name) ? value.name : value.to_s
    end
  end

  # The words for what a merge keeps, by kind.
  def merge_keeps(record)
    case record
    when Opportunity then "every Email, Interview, Participant, Stage change and Follow-up"
    when Company then "every Opportunity, Contact and email domain"
    when Contact then "every email address, Participant and Interview"
    end
  end
end
