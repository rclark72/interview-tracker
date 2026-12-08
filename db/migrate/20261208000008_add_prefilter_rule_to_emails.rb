# Was 20261208000005, which clashed with CreateExtractions and stopped every migration. A
# database that already has the column skips it.
class AddPrefilterRuleToEmails < ActiveRecord::Migration[8.1]
  def change
    return if column_exists?(:emails, :prefilter_rule)

    # The prefilter rule that passed or stopped the Email; blank until the prefilter has run.
    add_column :emails, :prefilter_rule, :string
  end
end
