# The time zone the owner had before the Demo replaced it with the browser's (onboarding spec,
# section 8), given back when they set it up for real.
class AddTimeZoneBeforeDemoToSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :settings, :time_zone_before_demo, :string
  end
end
