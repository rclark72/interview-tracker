# Owners who already have mail never see first run: setup counts as finished on any database
# that has an Email (onboarding spec, section 3). Their Settings row is made if there isn't one.
class FinishSetupForExistingOwners < ActiveRecord::Migration[8.1]
  class Setting < ActiveRecord::Base
    self.table_name = "settings"
  end

  def up
    return unless select_value("SELECT 1 FROM emails LIMIT 1")

    Setting.reset_column_information
    setting = Setting.first || Setting.new
    setting.update!(setup_finished_at: Time.current) unless setting.setup_finished_at
  end

  def down
    # Nothing to undo: the setup progress columns go with the migration before this one.
  end
end
