# Words for the hand merge picker.
module MergesHelper
  def merge_label(record)
    case record
    when Opportunity then opportunity_label(record)
    when Company then record.name
    when Contact then [ record.display_name, *record.addresses.map(&:address) ].uniq.join(" · ")
    end
  end
end
