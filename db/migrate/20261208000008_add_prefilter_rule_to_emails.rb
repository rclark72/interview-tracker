class AddPrefilterRuleToEmails < ActiveRecord::Migration[8.1]
  def change
    # The prefilter rule that passed or stopped the Email; blank until the prefilter has run.
    add_column :emails, :prefilter_rule, :string
  end
end
