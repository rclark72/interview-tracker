class AddPrefilterRuleToEmails < ActiveRecord::Migration[8.1]
  # Was numbered 20261208000005, the same as CreateExtractions, which stopped every migration
  # from running. A database that already has the column skips it.
  def change
    # The prefilter rule that passed or stopped the Email; blank until the prefilter has run.
    add_column :emails, :prefilter_rule, :string unless column_exists?(:emails, :prefilter_rule)
  end
end
