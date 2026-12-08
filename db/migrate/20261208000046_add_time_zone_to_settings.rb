class AddTimeZoneToSettings < ActiveRecord::Migration[8.1]
  def change
    # The zone every page shows dates and times in, as an ActiveSupport::TimeZone name.
    add_column :settings, :time_zone, :string, null: false, default: "Eastern Time (US & Canada)"
  end
end
