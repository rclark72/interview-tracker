require "rails_helper"

RSpec.describe DemoLoader do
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
end
