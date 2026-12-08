module FilteredEmailsHelper
  RULE_LABELS = { "noise_list" => "Noise list", "no_match" => "No keyword matched" }.freeze

  # The prefilter rule that stopped an Email, as the owner reads it.
  def filtered_rule_label(rule)
    RULE_LABELS.fetch(rule, rule.to_s.humanize)
  end
end
