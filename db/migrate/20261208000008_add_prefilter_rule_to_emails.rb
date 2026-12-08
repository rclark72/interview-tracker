class AddPrefilterRuleToEmails < ActiveRecord::Migration[8.1]
  # Renumbered from 20261208000005, which it shared with CreateExtractions. A database that already
  # ran it under the old number has the column, so it is added only when missing.
  def up
    # The prefilter rule that passed or stopped the Email; blank until the prefilter has run.
    add_column :emails, :prefilter_rule, :string unless column_exists?(:emails, :prefilter_rule)
  end

  def down
    remove_column :emails, :prefilter_rule
  end
end
