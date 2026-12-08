require "rails_helper"

RSpec.describe DemoLoader do
  include ActiveSupport::Testing::TimeHelpers

  def load_demo(time_zone: "Eastern Time (US & Canada)")
    DemoLoader.call(time_zone:)
  end

  it "gives a believable pipeline: every Stage, upcoming and proposed Interviews, histories from Emails" do
    load_demo

    expect(Opportunity.distinct.pluck(:stage)).to match_array(Stage::ALL)
    expect(Interview.upcoming.where(starts_at: ..1.week.from_now)).to exist
    expect(Interview.proposed).to exist
    expect(Opportunity.where(company: nil)).to exist
    expect(Opportunity.unmerged).to all(satisfy { |opportunity| opportunity.emails.any? })
    expect(StageChange.email.count).to be > StageChange.where.not(cause: :email).count
    expect(StageChanges.before_ghosted(Opportunity.ghosted.sole)).to eq("screening")
  end

  it "dates everything from when it is loaded, in the owner's time zone" do
    loaded_at = Time.utc(2027, 3, 10, 17, 30)
    travel_to(loaded_at) { load_demo(time_zone: "Pacific Time (US & Canada)") }

    expect(Setting.current.time_zone).to eq("Pacific Time (US & Canada)")
    expect(Email.pluck(:sent_at)).to all(be_between(loaded_at - 60.days, loaded_at))
    expect(StageChange.pluck(:changed_at)).to all(be_between(loaded_at - 60.days, loaded_at))
    upcoming = Interview.scheduled.where(starts_at: loaded_at..)
    expect(upcoming.count).to be >= 3
    expect(upcoming.map(&:starts_at)).to all(be < loaded_at + 1.week)
    expect(upcoming.map { _1.starts_at.in_time_zone("Pacific Time (US & Canada)").hour }).to all(be_between(9, 17))
  end

  it "takes the browser's time zone as well as a Settings one" do
    load_demo(time_zone: "America/Chicago")

    expect(Setting.current.time_zone).to eq("Central Time (US & Canada)")
  end
end
