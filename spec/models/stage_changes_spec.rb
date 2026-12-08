require "rails_helper"

# The Stage rules other than the Quiet period, which has its own spec.
RSpec.describe StageChanges do
  let(:now) { Time.zone.parse("2026-11-02 10:00") }

  def email(at: now, message_id: SecureRandom.uuid)
    Email.create!(email_attributes(message_id:, sent_at: at))
  end

  def start(stage)
    Opportunity.start!(stage:, at: now - 10.days, role_title: "Staff Engineer")
  end

  def history(opportunity)
    opportunity.stage_changes.reload.map { |change| [ change.from_stage, change.to_stage, change.cause ] }
  end

  def read(opportunity, to, at: now) = described_class.read_from_email(opportunity, to, email: email(at:))

  describe ".read_from_email" do
    it "moves forward and records the Email that caused it" do
      opportunity = start(:applied)
      mail = email

      read = described_class.read_from_email(opportunity, :interviewing, email: mail)

      expect(read).to be_moved
      expect(opportunity.reload.stage).to eq("interviewing")
      expect(read.change).to have_attributes(from_stage: "applied", to_stage: "interviewing", cause: "email",
                                             email: mail, changed_at: now)
    end

    it "refuses to move back" do
      opportunity = start(:interviewing)

      expect(read(opportunity, :screening)).to have_attributes(outcome: :refused, change: nil)
      expect(opportunity.reload.stage).to eq("interviewing")
      expect(opportunity.stage_changes.count).to eq(1)
    end

    it "moves to Rejected or Withdrawn from any open Stage" do
      expect(read(start(:offer), :rejected).change.to_stage).to eq("rejected")
      expect(read(start(:prospect), :withdrawn).change.to_stage).to eq("withdrawn")
    end

    it "never leaves a final Stage" do
      %w[rejected withdrawn].each do |final|
        opportunity = start(final)

        %w[prospect applied offer withdrawn rejected].excluding(final).each do |to|
          expect(read(opportunity, to).outcome).to eq(:refused)
        end
        expect(opportunity.reload.stage).to eq(final)
      end
    end

    it "cannot make an Opportunity Ghosted" do
      expect(read(start(:applied), :ghosted).outcome).to eq(:refused)
    end

    it "changes nothing when the Email names the Stage already held, or none" do
      opportunity = start(:screening)

      expect(read(opportunity, :screening).outcome).to eq(:unchanged)
      expect(read(opportunity, nil).outcome).to eq(:unchanged)
      expect(opportunity.stage_changes.count).to eq(1)
    end

    it "takes a Ghosted Opportunity forward from the Stage it had before" do
      opportunity = start(:screening)
      described_class.ghost!(opportunity, at: now)

      expect(read(opportunity, :interviewing, at: now + 1.day)).to be_moved

      expect(opportunity.reload.stage).to eq("interviewing")
      expect(read(opportunity, :screening).outcome).to eq(:refused)
    end

    it "returns a Ghosted Opportunity to the Stage it had before when the Email names none, or one behind it" do
      opportunity = start(:interviewing)
      described_class.ghost!(opportunity, at: now)

      expect(read(opportunity, nil, at: now + 2.days).outcome).to eq(:reopened)
      expect(opportunity.reload.stage).to eq("interviewing")
      expect(history(opportunity).last).to eq([ "ghosted", "interviewing", "email" ])

      described_class.ghost!(opportunity, at: now + 30.days)
      expect(read(opportunity, :screening, at: now + 31.days).outcome).to eq(:reopened)
      expect(opportunity.reload.stage).to eq("interviewing")
    end

    it "reopens to the Stage before the latest Ghosted, even when a backfilled Email is dated earlier" do
      opportunity = start(:applied)
      described_class.ghost!(opportunity, at: now)
      read(opportunity, nil, at: now - 1.day)
      read(opportunity, :offer, at: now - 1.day)
      described_class.ghost!(opportunity, at: now + 20.days)

      expect(described_class.before_ghosted(opportunity)).to eq("offer")
    end
  end

  describe ".ghost!" do
    it "moves an open Stage past Prospect to Ghosted, caused by the Quiet period" do
      %w[applied screening interviewing offer].each do |stage|
        opportunity = start(stage)

        change = described_class.ghost!(opportunity, at: now)

        expect(opportunity.reload.stage).to eq("ghosted")
        expect(change).to have_attributes(from_stage: stage, cause: "quiet_period", email: nil)
      end
    end

    it "never ghosts a Prospect, a final Stage or a Ghosted Opportunity" do
      %w[prospect rejected withdrawn].each do |stage|
        expect { described_class.ghost!(start(stage), at: now) }.to raise_error(Opportunity::StageNotAllowed)
      end
      ghosted = start(:applied).tap { described_class.ghost!(_1, at: now) }
      expect { described_class.ghost!(ghosted, at: now) }.to raise_error(Opportunity::StageNotAllowed)
    end
  end

  describe ".by_hand!" do
    it "moves anywhere, including back and out of a final Stage, and records it" do
      opportunity = start(:rejected)

      described_class.by_hand!(opportunity, :interviewing, at: now)
      described_class.by_hand!(opportunity, :applied, at: now + 1.hour)

      expect(opportunity.reload.stage).to eq("applied")
      expect(history(opportunity)).to eq([
        [ nil, "rejected", "by_hand" ],
        [ "rejected", "interviewing", "by_hand" ],
        [ "interviewing", "applied", "by_hand" ]
      ])
    end

    it "does nothing when the Opportunity already holds that Stage" do
      expect(described_class.by_hand!(start(:applied), :applied)).to be_nil
    end

    it "refuses an unknown Stage" do
      expect { described_class.by_hand!(start(:applied), :hired) }.to raise_error(Opportunity::StageNotAllowed)
    end
  end
end
