require "rails_helper"

RSpec.describe Interview do
  let(:opportunity) { Opportunity.start!(stage: :screening) }

  it "has no time while proposed" do
    expect(Interview.new(opportunity:, kind: :technical, status: :proposed)).to be_valid
    expect(Interview.new(opportunity:, kind: :technical, status: :proposed, starts_at: Time.current))
      .not_to be_valid
  end

  it "needs a time once scheduled or done" do
    expect(Interview.new(opportunity:, kind: :onsite, status: :scheduled)).not_to be_valid
    expect(Interview.new(opportunity:, kind: :onsite, status: :done, starts_at: Time.current)).to be_valid
  end

  it "keeps the zone its time was given in" do
    interview = Interview.create!(opportunity:, kind: :phone_screen, status: :scheduled,
                                  starts_at: Time.utc(2026, 12, 10, 17), time_zone: "America/Chicago",
                                  duration_minutes: 30)

    expect(interview.local_starts_at.hour).to eq(11)
    expect(interview.ends_at).to eq(Time.utc(2026, 12, 10, 17, 30))
    expect(Interview.new(opportunity:, kind: :other, status: :cancelled, time_zone: "Mars/Olympus"))
      .not_to be_valid
  end

  it "has many Contacts" do
    interview = Interview.create!(opportunity:, kind: :technical, status: :proposed)
    interview.contacts << Contact.create!(name: "Jo") << Contact.create!(name: "Sam")

    expect(interview.contacts.map(&:name)).to contain_exactly("Jo", "Sam")
  end

  it "keeps the times it was moved from, oldest first, but not when it is first scheduled" do
    moved = Interview.create!(opportunity: Opportunity.start!(stage: "screening"), kind: :phone_screen, status: :proposed)
    moved.update!(status: :scheduled, starts_at: Time.utc(2026, 12, 15, 18))
    moved.update!(starts_at: Time.utc(2026, 12, 8, 18))
    moved.update!(status: :proposed, starts_at: nil)

    expect(moved.reload.earlier_times).to eq([ Time.utc(2026, 12, 8, 18), Time.utc(2026, 12, 15, 18) ])
    expect(moved.held_time?(Time.utc(2026, 12, 15, 18))).to be(true)
  end
end
