require "rails_helper"

RSpec.describe WeekStrip do
  let(:today) { Date.new(2026, 12, 8) }

  def interview(opportunity = Opportunity.start!, at:, status: :scheduled)
    Interview.create!(opportunity:, kind: :technical, status:, starts_at: at)
  end

  it "runs from today for seven days and places each scheduled Interview on its day" do
    on_thursday = interview(at: Time.zone.local(2026, 12, 10, 14))
    interview(at: Time.zone.local(2026, 12, 15, 9))
    interview(at: Time.zone.local(2026, 12, 7, 9))
    interview(at: Time.zone.local(2026, 12, 11, 9), status: :cancelled)

    days = described_class.new(today:).days

    expect(days.map(&:date)).to eq((today..today + 6).to_a)
    expect(days.flat_map(&:interviews)).to eq([ on_thursday ])
    expect(days[2].interviews).to eq([ on_thursday ])
  end

  it "leaves out Interviews of merged-away Opportunities" do
    kept = Opportunity.start!
    merged = Opportunity.start!(merged_into: kept)
    interview(merged, at: Time.zone.local(2026, 12, 9, 10))

    expect(described_class.new(today:).days.flat_map(&:interviews)).to be_empty
  end
end
