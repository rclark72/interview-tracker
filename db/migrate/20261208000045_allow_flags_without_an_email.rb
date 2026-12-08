class AllowFlagsWithoutAnEmail < ActiveRecord::Migration[8.1]
  def change
    # A move to Ghosted is Flagged, but no Email caused it: the Quiet period ran out.
    change_column_null :flags, :email_id, true
  end
end
