class AddPrefilterRuleToEmails < ActiveRecord::Migration[8.1]
  def change
    # The prefilter rule that passed or stopped the Email; blank until the prefilter has run.
    # This shared version 20261208000005 with CreateExtractions, so a database may already have
    # the column under that version.
    add_column :emails, :prefilter_rule, :string unless column_exists?(:emails, :prefilter_rule)
  end
end
