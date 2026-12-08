require "rails_helper"

RSpec.describe HomePage do
  let(:today) { Date.current }

  def start(stage, **attributes)
    Opportunity.start!(stage:, role_title: "Engineer", **attributes)
  end

  def schedule(opportunity, at, status: :scheduled)
    Interview.create!(opportunity:, kind: :technical, status:, starts_at: at)
  end

  it "has a column per open Stage and one Closed column" do
    applied = start(:applied)
    rejected = start(:applied).tap { _1.change_stage_by_hand!(:rejected) }
    ghosted = start(:screening).tap(&:ghost!)

    columns = described_class.new.columns

    expect(columns.keys).to eq(%w[prospect applied screening interviewing offer closed])
    expect(columns["applied"]).to eq([ applied ])
    expect(columns["closed"]).to contain_exactly(rejected, ghosted)
  end

  it "leaves merged Opportunities off the board and the week strip" do
    kept = start(:applied)
    merged = start(:applied).tap { _1.update!(merged_into: kept) }
    schedule(merged, 1.day.from_now)

    home = described_class.new

    expect(home.columns["applied"]).to eq([ kept ])
    expect(home.days.flat_map(&:interviews)).to be_empty
  end

  it "puts the soonest next Interview first in a column" do
    later = start(:interviewing)
    sooner = start(:interviewing)
    none = start(:interviewing)
    schedule(later, 3.days.from_now)
    schedule(sooner, 1.day.from_now)

    expect(described_class.new.columns["interviewing"]).to eq([ sooner, later, none ])
  end

  it "shows scheduled Interviews on their day for today and the next six days" do
    opportunity = start(:interviewing)
    tomorrow = schedule(opportunity, (today + 1).in_time_zone.change(hour: 9))
    schedule(opportunity, (today + 7).in_time_zone.change(hour: 9))
    schedule(opportunity, (today - 1).in_time_zone.change(hour: 9))
    Interview.create!(opportunity:, kind: :onsite, status: :proposed)

    days = described_class.new(today:).days

    expect(days.map(&:date)).to eq((today..(today + 6)).to_a)
    expect(days.first).to be_today
    expect(days.flat_map(&:interviews)).to eq([ tomorrow ])
    expect(days.second.interviews).to eq([ tomorrow ])
  end
end
