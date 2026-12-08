# A reschedule moves the same Interview, which keeps the times it was moved from, so an Email read
# out of order that names one of them still finds it. time_read_at is when the Email or invite
# that last set or cleared its time was sent: an older one no longer moves it.
class InterviewEarlierTimes < ActiveRecord::Migration[8.1]
  def change
    change_table :interviews, bulk: true do |t|
      t.json :earlier_starts_at, null: false, default: []
      t.datetime :time_read_at
    end
  end
end
