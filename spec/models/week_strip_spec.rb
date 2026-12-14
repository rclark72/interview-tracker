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

  def follow_up(opportunity = Opportunity.start!(stage: "applied"), due_on:, what: "Send the references")
    opportunity.follow_ups.add_by_hand!(what:, due_on:)
  end

  it "places each open Follow-up on the day it is due" do
    on_friday = follow_up(due_on: Date.new(2026, 12, 11))
    on_today = follow_up(due_on: today)
    follow_up(due_on: Date.new(2026, 12, 15))
    follow_up(due_on: Date.new(2026, 12, 12)).done!

    days = described_class.new(today:).days

    expect(days.flat_map(&:follow_ups)).to contain_exactly(on_today, on_friday)
    expect(days[0].follow_ups).to eq([ on_today ])
    expect(days[3].follow_ups).to eq([ on_friday ])
  end

  it "puts the open Follow-ups due before today in Overdue, oldest first" do
    yesterday = follow_up(due_on: today - 1)
    last_week = follow_up(due_on: today - 7)
    follow_up(due_on: today - 2).not_needed!
    follow_up(due_on: today)

    expect(described_class.new(today:).overdue).to eq([ last_week, yesterday ])
  end

  it "leaves out Follow-ups of merged-away Opportunities" do
    kept = Opportunity.start!
    merged = Opportunity.start!(merged_into: kept)
    follow_up(merged, due_on: today)
    follow_up(merged, due_on: today - 1)

    strip = described_class.new(today:)
    expect(strip.days.flat_map(&:follow_ups)).to be_empty
    expect(strip.overdue).to be_empty
  end

  it "leaves out Interviews of merged-away Opportunities" do
    kept = Opportunity.start!
    merged = Opportunity.start!(merged_into: kept)
    interview(merged, at: Time.zone.local(2026, 12, 9, 10))

    expect(described_class.new(today:).days.flat_map(&:interviews)).to be_empty
  end
end
