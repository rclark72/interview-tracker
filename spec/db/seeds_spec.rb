require "rails_helper"

RSpec.describe "db/seeds.rb" do
  def seed
    expect { load Rails.root.join("db/seeds.rb") }.to output.to_stdout
  end

  it "gives a believable pipeline: every Stage, upcoming and proposed Interviews, histories from Emails" do
    seed

    expect(Opportunity.distinct.pluck(:stage)).to match_array(Stage::ALL)
    expect(Interview.upcoming.where(starts_at: ..1.week.from_now)).to exist
    expect(Interview.proposed).to exist
    expect(Opportunity.where(company: nil)).to exist
    expect(Opportunity.all).to all(satisfy { |opportunity| opportunity.emails.any? })
    expect(StageChange.email.count).to be > StageChange.where.not(cause: :email).count
    expect(StageChanges.before_ghosted(Opportunity.ghosted.sole)).to eq("screening")
  end

  it "does nothing a second time" do
    seed

    expect { seed }.not_to change(Opportunity, :count)
  end

  it "can be destroyed with its history" do
    seed

    expect { Opportunity.find_each(&:destroy!) }.to change(StageChange, :count).to(0)
  end
end
