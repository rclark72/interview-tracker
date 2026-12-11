# Words and pieces for the hand merge: the picker's cards and the compare view's column headers,
# and the Merge's line in the history.
module MergesHelper
  # Who or what a Merge merged away, as "Merged with X" names it: as the picker named it then,
  # with the addresses a Contact gave to the one they went into.
  def merged_with_label(merge) = merge_label(merge.other, addresses: merge.other_addresses)

  # addresses: a Contact's, when not their own now.
  def merge_label(record, addresses: nil)
    case record
    when Opportunity then opportunity_label(record)
    when Company, Agency then record.name
    when Contact then [ record.name.presence, *(addresses || record.addresses.map(&:address)) ].compact.uniq.join(" · ")
    end
  end

  # The record's mark, name and the line under it, as on a Home board card.
  def merge_identity(record, size: 26)
    name = record.display_name
    line = case record
    when Opportunity then record.role_title.presence || "Role not known yet"
    when Company, Agency then record.domain_names.join(" · ").presence
    when Contact then record.addresses.map(&:address).join(" · ").presence
    end
    company = record.is_a?(Opportunity) ? record.company : (record if record.is_a?(Company))
    tag.div(class: "row nowrap mg-id") do
      safe_join([ brand_mark(name, size:, company:),
                  tag.div { safe_join([ tag.div(name, class: "co"), (tag.div(line, class: "sm role") if line) ]) } ])
    end
  end

  # Who a Merge suggestion of two Companies, Agencies or Contacts names, as the Review list shows
  # it: "Companies: Acme and Acme Robotics", or "Contacts at Acme: Sarah (sarah@acme.example) and
  # Sarah Chen", each Contact with their own addresses. Two Opportunities are links to their pages
  # instead.
  def merge_suggestion_names(suggestion)
    names = suggestion.records.map { merge_suggestion_label(_1) }
    "#{suggestion.heading}: #{names.to_sentence(two_words_connector: ' and ')}"
  end

  # A Contact's name with their addresses beside it, or their addresses alone; any other record's
  # name.
  def merge_suggestion_label(record)
    addresses = record.is_a?(Contact) ? record.addresses.map(&:address) : []
    return addresses.join(", ") if record.name.blank?

    addresses.any? ? "#{record.name} (#{addresses.join(', ')})" : record.name
  end

  def merge_stage(opportunity)
    tag.span(stage_label(opportunity.stage), class: "st mg-st st-#{opportunity.stage}")
  end

  # What comes along from a record, counted.
  def merge_counts(record)
    counts = case record
    when Opportunity then { "Interviews" => record.interviews.size, "Emails" => record.emails.size, "Follow-ups" => record.follow_ups.size }
    when Company, Agency then { "Opportunities" => record.opportunities.size, "Contacts" => record.contacts.size }
    when Contact then { "Opportunities" => record.opportunities.size, "Interviews" => record.interviews.size }
    end
    tag.div(class: "mg-counts") do
      safe_join(counts.map { |label, count| tag.span { safe_join([ tag.b(count), " ", label ]) } })
    end
  end

  # The fields that hold the same value on both sides, by label.
  def merge_same_labels(merge)
    differing = merge.differences.map(&:field)
    (merge.kind.fields - differing).select { merge.kept.public_send(_1).present? }.map { field_label(_1) }
  end

  # The picker's text for search: name, Role and any domains or addresses, lower case.
  def merge_search_text(record)
    merge_label(record).to_s.downcase + (record.is_a?(HasEmailDomains) ? " #{record.domain_names.join(' ')}" : "")
  end
end
