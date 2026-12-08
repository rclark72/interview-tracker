require "rails_helper"
require "rake"

# The demo itself is DemoLoader's (spec/services/demo_loader_spec.rb); db:seed only starts it (Demo.start!).
RSpec.describe "db/seeds.rb" do
  def seed
    expect { load Rails.root.join("db/seeds.rb") }.to output.to_stdout
  end

  it "loads the demo in the time zone of the Settings" do
    Setting.create!(time_zone: "Pacific Time (US & Canada)")
    allow(DemoLoader).to receive(:call)

    seed

    expect(DemoLoader).to have_received(:call).with(time_zone: "Pacific Time (US & Canada)")
  end

  it "starts the Demo itself, so a seeded tracker shows the demo banner and reads no mail" do
    allow(DemoLoader).to receive(:call)

    seed

    expect(Demo).to be_running
  end

  it "does nothing once setup has finished" do
    Setting.create!(setup_finished_at: Time.current)
    allow(DemoLoader).to receive(:call)

    seed

    expect(DemoLoader).not_to have_received(:call)
  end

  it "does nothing a second time" do
    seed

    expect { seed }.not_to change(Opportunity, :count)
  end

  it "leaves a database that db:prepare creates empty, so first run opens the welcome" do
    allow(Rake.application).to receive(:top_level_tasks).and_return([ "db:prepare" ])

    expect { seed }.not_to change(Opportunity, :count)
  end

  it "still loads the demo when db:seed runs alongside db:prepare" do
    allow(Rake.application).to receive(:top_level_tasks).and_return([ "db:prepare", "db:seed" ])
    allow(DemoLoader).to receive(:call)

    seed

    expect(DemoLoader).to have_received(:call)
  end
end
