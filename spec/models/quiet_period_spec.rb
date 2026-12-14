require "rails_helper"

# The Quiet period counting down while an Opportunity waits on the other side (release one spec,
# section 11): "quiet since <date>, Ghosted on <date>".
RSpec.describe QuietPeriod do
  include ActiveSupport::Testing::TimeHelpers

  let(:now) { Time.zone.parse("2026-11-02 10:00") }

  def start(stage)
    Opportunity.start!(stage:, at: now - 10.days, role_title: "Staff Engineer")
  end

  def countdown(opportunity, at: now)
    travel_to(at) { described_class.new(opportunity).countdown }
  end

  describe "#countdown" do
    it "is quiet since the clock last restarted, and Ghosted on the day its Quiet period runs out" do
      opportunity = start(:screening)
      opportunity.emails << Email.create!(email_attributes(sent_at: now - 3.days))

      expect(countdown(opportunity)).to have_attributes(quiet_since: Date.new(2026, 10, 30), ghosted_on: Date.new(2026, 11, 13))
    end

    it "is nothing for a Prospect or a closed Opportunity" do
      %i[prospect rejected withdrawn].each { expect(countdown(start(_1))).to be_nil }
      expect(countdown(start(:applied).tap { StageChanges.ghost!(_1, at: now) })).to be_nil
    end

    it "is nothing while the owner has any open Follow-up" do
      opportunity = start(:applied)
      opportunity.follow_ups.add_by_hand!(what: "Research the team", due_on: now.to_date)

      expect(countdown(opportunity)).to be_nil
    end

    it "is nothing while a scheduled Interview is still ahead, and back once it has taken place" do
      opportunity = start(:interviewing)
      opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: now + 2.days)

      expect(countdown(opportunity)).to be_nil
      expect(countdown(opportunity, at: now + 3.days)).to have_attributes(
        quiet_since: Date.new(2026, 11, 4), ghosted_on: Date.new(2026, 11, 18)
      )
    end
  end

  describe ".countdowns" do
    def queries
      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
      count
    end

    def board = Opportunity.includes(:interviews, :follow_ups).to_a

    it "works out every waiting Opportunity's countdown, in the same few queries however many there are" do
      travel_to now do
        heard = start(:screening).tap { _1.emails << Email.create!(email_attributes(sent_at: now - 3.days)) }
        quiet = start(:applied)
        busy = start(:applied).tap { _1.follow_ups.add_by_hand!(what: "Research the team", due_on: nil) }
        prospect = start(:prospect)

        countdowns = described_class.countdowns(board)

        expect(countdowns[heard.id]).to have_attributes(quiet_since: Date.new(2026, 10, 30), ghosted_on: Date.new(2026, 11, 13))
        expect(countdowns[quiet.id]).to have_attributes(quiet_since: Date.new(2026, 10, 23), ghosted_on: Date.new(2026, 11, 22))
        expect(countdowns.keys).not_to include(busy.id, prospect.id)

        one = board.select { _1.id == heard.id }
        few = queries { described_class.countdowns(one) }
        3.times { start(:screening).emails << Email.create!(email_attributes(sent_at: now - 1.day)) }
        many = board
        expect(queries { described_class.countdowns(many) }).to eq(few)
      end
    end
  end
end
