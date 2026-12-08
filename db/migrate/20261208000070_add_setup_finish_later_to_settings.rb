# Finish later (onboarding spec, section 6): when the owner left setup for the tracker. From then
# the tracker opens with the Finish setting up banner instead of sending them back to the welcome.
class AddSetupFinishLaterToSettings < ActiveRecord::Migration[8.1]
  def change
    add_column :settings, :setup_finish_later_at, :datetime
  end
end
