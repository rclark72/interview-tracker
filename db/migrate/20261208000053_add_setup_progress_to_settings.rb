# First-run setup progress (onboarding spec, section 3): each step's state (done or skipped; a
# step not listed is not yet), the step the owner is on, when setup finished, and whether the
# Demo is loaded.
class AddSetupProgressToSettings < ActiveRecord::Migration[8.1]
  def change
    change_table :settings, bulk: true do |t|
      t.json :setup_steps, default: {}, null: false
      t.string :setup_step
      t.datetime :setup_finished_at
      t.boolean :demo_loaded, default: false, null: false
    end
  end
end
