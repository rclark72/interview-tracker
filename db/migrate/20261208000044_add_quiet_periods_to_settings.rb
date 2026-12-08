class AddQuietPeriodsToSettings < ActiveRecord::Migration[8.1]
  def change
    # One Quiet period per Stage past Prospect, in days (release one spec, section 11).
    add_column :settings, :applied_quiet_days, :integer, null: false, default: 30
    add_column :settings, :screening_quiet_days, :integer, null: false, default: 14
    add_column :settings, :interviewing_quiet_days, :integer, null: false, default: 14
    add_column :settings, :offer_quiet_days, :integer, null: false, default: 10
  end
end
