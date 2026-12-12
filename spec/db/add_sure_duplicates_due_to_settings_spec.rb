require "rails_helper"
require Rails.root.join("db/migrate/20261212015024_add_sure_duplicates_due_to_settings")

# When every Merge became automatic when sure and undoable, the Companies, Agencies and Contacts
# already in the tracker, and the open Merge suggestions, are checked once against the new rules
# (docs/adr/0004-every-merge-automatic-and-undoable.md). The migration only marks that pass due:
# bin/setup migrates before Redis starts, and each Merge queues jobs, so the pass itself runs as a
# job once the app does (MergeSureDuplicatesJob).
RSpec.describe AddSureDuplicatesDueToSettings do
  include ActiveJob::TestHelper

  def migrate
    ActiveRecord::Migration.suppress_messages do
      described_class.new.migrate(:down)
      described_class.new.migrate(:up)
    end
    Setting.reset_column_information
  end

  after { Setting.reset_column_information }

  it "marks the pass due on a tracker in use, merging nothing and queueing nothing yet" do
    Setting.current.save!
    acme = Company.create!(name: "Acme")
    acme_inc = Company.create!(name: "Acme, Inc.")
    clear_enqueued_jobs

    expect { migrate }.not_to have_enqueued_job

    expect(Setting.current).to be_sure_duplicates_due
    expect(acme_inc.reload.merged_into_id).to be_nil
    expect([ Merge.count, Flag.count ]).to eq([ 0, 0 ])
    expect(acme.reload.merged_into_id).to be_nil
  end

  it "runs while Redis is down, as when bin/setup migrates before the app starts" do
    Setting.current.save!
    Company.create!(name: "Acme")
    Company.create!(name: "Acme, Inc.")
    allow_any_instance_of(ActiveJob::Base).to receive(:enqueue).and_raise(RedisClient::CannotConnectError)

    expect { migrate }.not_to raise_error

    expect(Setting.current).to be_sure_duplicates_due
  end

  it "leaves a new tracker's Settings with nothing due" do
    migrate

    expect(Setting.current).not_to be_sure_duplicates_due
  end
end
