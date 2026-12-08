require "rails_helper"

RSpec.describe Opportunity do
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

  describe ".start!" do
    it "records the first Stage change with its cause" do
      mail = email
      opportunity = Opportunity.start!(stage: :prospect, cause: :email, email: mail, at: now)

      expect(opportunity.stage).to eq("prospect")
      expect(opportunity.stage_changes.sole).to have_attributes(
        from_stage: nil, to_stage: "prospect", cause: "email", email: mail, changed_at: now
      )
    end

    it "refuses to start Ghosted" do
      expect { Opportunity.start!(stage: :ghosted) }.to raise_error(Opportunity::StageNotAllowed)
    end
  end

  describe "#move_by_email!" do
    it "moves forward and records the Email that caused it" do
      opportunity = start(:applied)
      mail = email

      change = opportunity.move_by_email!(:interviewing, email: mail)

      expect(opportunity.reload.stage).to eq("interviewing")
      expect(change).to have_attributes(from_stage: "applied", to_stage: "interviewing", cause: "email",
                                        email: mail, changed_at: now)
    end

    it "refuses to move back" do
      opportunity = start(:interviewing)

      expect { opportunity.move_by_email!(:screening, email: email) }
        .to raise_error(Opportunity::StageNotAllowed)
      expect(opportunity.reload.stage).to eq("interviewing")
      expect(opportunity.stage_changes.count).to eq(1)
    end

    it "moves to Rejected or Withdrawn from any open Stage" do
      expect(start(:offer).move_by_email!(:rejected, email: email).to_stage).to eq("rejected")
      expect(start(:prospect).move_by_email!(:withdrawn, email: email).to_stage).to eq("withdrawn")
    end

    it "never leaves a final Stage" do
      %w[rejected withdrawn].each do |final|
        opportunity = start(final)

        %w[prospect applied offer withdrawn rejected].excluding(final).each do |to|
          expect { opportunity.move_by_email!(to, email: email) }.to raise_error(Opportunity::StageNotAllowed)
        end
        expect(opportunity.reload.stage).to eq(final)
      end
    end

    it "cannot make an Opportunity Ghosted" do
      expect { start(:applied).move_by_email!(:ghosted, email: email) }
        .to raise_error(Opportunity::StageNotAllowed)
    end

    it "does nothing when the Email names the Stage already held" do
      opportunity = start(:screening)

      expect(opportunity.move_by_email!(:screening, email: email)).to be_nil
      expect(opportunity.stage_changes.count).to eq(1)
    end

    it "takes a Ghosted Opportunity forward from the Stage it had before" do
      opportunity = start(:screening)
      opportunity.ghost!(at: now)

      opportunity.move_by_email!(:interviewing, email: email(at: now + 1.day))

      expect(opportunity.reload.stage).to eq("interviewing")
      expect { opportunity.ghost!(at: now + 30.days) }.not_to raise_error
      expect { opportunity.move_by_email!(:screening, email: email) }.to raise_error(Opportunity::StageNotAllowed)
    end
  end

  describe "#ghost!" do
    it "moves an open Stage past Prospect to Ghosted, caused by the Quiet period" do
      %w[applied screening interviewing offer].each do |stage|
        opportunity = start(stage)

        change = opportunity.ghost!(at: now)

        expect(opportunity.reload.stage).to eq("ghosted")
        expect(change).to have_attributes(from_stage: stage, cause: "quiet_period", email: nil)
      end
    end

    it "never ghosts a Prospect, a final Stage or a Ghosted Opportunity" do
      %w[prospect rejected withdrawn].each do |stage|
        expect { start(stage).ghost!(at: now) }.to raise_error(Opportunity::StageNotAllowed)
      end
      ghosted = start(:applied).tap { |opportunity| opportunity.ghost!(at: now) }
      expect { ghosted.ghost!(at: now) }.to raise_error(Opportunity::StageNotAllowed)
    end
  end

  describe "#reopen_from_ghosted!" do
    it "returns a Ghosted Opportunity to the Stage it had before" do
      opportunity = start(:interviewing)
      opportunity.ghost!(at: now)

      opportunity.reopen_from_ghosted!(email: email(at: now + 2.days))

      expect(opportunity.reload.stage).to eq("interviewing")
      expect(history(opportunity).last).to eq([ "ghosted", "interviewing", "email" ])
    end

    it "uses the Stage before the latest Ghosted, even when a backfilled Email is dated earlier" do
      opportunity = start(:applied)
      opportunity.ghost!(at: now)
      opportunity.reopen_from_ghosted!(email: email(at: now - 1.day))
      opportunity.move_by_email!(:offer, email: email(at: now - 1.day))
      opportunity.ghost!(at: now + 20.days)

      expect(opportunity.stage_before_ghosted).to eq("offer")
    end

    it "refuses an Opportunity that is not Ghosted" do
      expect { start(:applied).reopen_from_ghosted!(email: email) }.to raise_error(Opportunity::StageNotAllowed)
    end
  end

  describe "#waiting_on_them" do
    it "is quiet since the clock last restarted, and Ghosted on the day its Quiet period runs out" do
      opportunity = start(:screening)
      opportunity.emails << email(at: now - 3.days)

      expect(opportunity.waiting_on_them(now:)).to have_attributes(
        quiet_since: Date.new(2026, 10, 30), ghosted_on: Date.new(2026, 11, 13)
      )
    end

    it "is nothing for a Prospect or a closed Opportunity" do
      %i[prospect rejected withdrawn].each { expect(start(_1).waiting_on_them(now:)).to be_nil }
      expect(start(:applied).tap { _1.ghost!(at: now) }.waiting_on_them(now:)).to be_nil
    end

    it "is nothing while the owner has any open Follow-up" do
      opportunity = start(:applied)
      opportunity.follow_ups.add_by_hand!(what: "Research the team", due_on: now.to_date)

      expect(opportunity.waiting_on_them(now:)).to be_nil
    end

    it "is nothing while a scheduled Interview is still ahead, and back once it has taken place" do
      opportunity = start(:interviewing)
      opportunity.interviews.create!(kind: :technical, status: :scheduled, starts_at: now + 2.days)

      expect(opportunity.waiting_on_them(now:)).to be_nil
      expect(opportunity.waiting_on_them(now: now + 3.days)).to have_attributes(
        quiet_since: Date.new(2026, 11, 4), ghosted_on: Date.new(2026, 11, 18)
      )
    end
  end

  describe "#change_stage_by_hand!" do
    it "moves anywhere, including back and out of a final Stage, and records it" do
      opportunity = start(:rejected)

      opportunity.change_stage_by_hand!(:interviewing, at: now)
      opportunity.change_stage_by_hand!(:applied, at: now + 1.hour)

      expect(opportunity.reload.stage).to eq("applied")
      expect(history(opportunity)).to eq([
        [ nil, "rejected", "by_hand" ],
        [ "rejected", "interviewing", "by_hand" ],
        [ "interviewing", "applied", "by_hand" ]
      ])
    end

    it "refuses an unknown Stage" do
      expect { start(:applied).change_stage_by_hand!(:hired) }.to raise_error(Opportunity::StageNotAllowed)
    end
  end

  it "refuses to change the Stage outside the rules" do
    opportunity = start(:applied)

    expect(opportunity.update(stage: "offer")).to be(false)
    expect(opportunity.errors[:stage]).to include("changes only through a Stage change")
  end

  it "keeps Stage changes from being edited" do
    change = start(:applied).stage_changes.first

    expect { change.update!(to_stage: "offer") }.to raise_error(ActiveRecord::ReadOnlyRecord)
  end

  it "links to any number of Emails, and an Email to any number of Opportunities" do
    mail = email
    first, second = start(:applied), start(:prospect)
    first.emails << mail
    second.emails << mail

    expect(mail.opportunities).to contain_exactly(first, second)
    expect(email.opportunities).to be_empty
  end

  it "holds Role fields with a known employment type" do
    opportunity = start(:applied)

    expect(opportunity.update(role_employment_type: "contract_to_hire")).to be(true)
    expect(opportunity).to be_role_contract_to_hire
    expect(opportunity.update(role_employment_type: "gig")).to be(false)
  end
end
