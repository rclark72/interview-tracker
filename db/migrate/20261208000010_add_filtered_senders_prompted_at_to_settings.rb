class AddFilteredSendersPromptedAtToSettings < ActiveRecord::Migration[8.1]
  def change
    # When the owner opened or dismissed the prompt to skim the Filtered emails' senders, which
    # shows once after the first backfill.
    add_column :settings, :filtered_senders_prompted_at, :datetime
  end
end
