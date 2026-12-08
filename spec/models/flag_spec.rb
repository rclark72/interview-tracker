require "rails_helper"

RSpec.describe Flag do
  let(:email) { Email.create!(email_attributes(subject: "Next steps")) }
  let(:northwind) { Company.create!(name: "Northwind Freight") }

  def flag(record, **attributes)
    Flag.create!({ record:, email:, reason: :low_confidence, change_kind: :matched }.merge(attributes))
  end

  def link(opportunity)
    OpportunityEmail.create!(opportunity:, email:)
  end

  describe "#confirm!" do
    it "keeps the change and closes the Flag" do
      opportunity = Opportunity.start!(stage: "applied")
      link(opportunity)
      subject = flag(opportunity)

      subject.confirm!

      expect(subject).to be_confirmed
      expect(opportunity.emails).to include(email)
    end
  end

  describe "#undo!" do
    it "moves a flagged Stage back by hand" do
      opportunity = Opportunity.start!(stage: "interviewing")
      StageChanges.read_from_email(opportunity, "offer", email:)
      subject = flag(opportunity, change_kind: :stage, field_name: "stage", before_value: "interviewing",
                                  after_value: "offer", reason: :offer_or_final_stage)

      subject.undo!

      expect(opportunity.reload.stage).to eq("interviewing")
      expect(opportunity.stage_changes.last).to have_attributes(from_stage: "offer", to_stage: "interviewing", cause: "by_hand")
      expect(subject.reload).to be_undone
    end

    it "undoes a move to Ghosted with a hand Stage change" do
      opportunity = Opportunity.start!(stage: "screening")
      StageChanges.ghost!(opportunity, at: Time.current)
      subject = flag(opportunity, change_kind: :stage, field_name: "stage", before_value: "screening",
                                  after_value: "ghosted")

      subject.undo!

      expect(opportunity.reload.stage).to eq("screening")
      expect(opportunity.stage_changes.last.cause).to eq("by_hand")
    end

    it "takes a new Opportunity that started at a flagged Stage back to Prospect" do
      opportunity = Opportunity.start!(stage: "offer", cause: :email, email:)
      subject = flag(opportunity, change_kind: :stage, field_name: "stage", after_value: "offer",
                                  reason: :offer_or_final_stage)

      subject.undo!

      expect(opportunity.reload.stage).to eq("prospect")
    end

    it "refuses when the Stage has moved on since" do
      opportunity = Opportunity.start!(stage: "interviewing")
      StageChanges.read_from_email(opportunity, "offer", email:)
      subject = flag(opportunity, change_kind: :stage, field_name: "stage", before_value: "interviewing",
                                  after_value: "offer")
      StageChanges.by_hand!(opportunity, "rejected")

      expect { subject.undo! }.to raise_error(Flag::CannotUndo, /moved on to Rejected/)
      expect(subject.reload).to be_open
      expect(opportunity.reload.stage).to eq("rejected")
    end

    it "puts a flagged field back" do
      opportunity = Opportunity.start!(role_title: "Staff Engineer")
      subject = flag(opportunity, change_kind: :field, field_name: "role_title", before_value: nil,
                                  after_value: "Staff Engineer")

      subject.undo!

      expect(opportunity.reload.role_title).to be_nil
    end

    it "takes the Email off an Opportunity it was matched to" do
      opportunity = Opportunity.start!(stage: "applied")
      link(opportunity)

      flag(opportunity).undo!

      expect(opportunity.reload.emails).to be_empty
      expect(Opportunity.exists?(opportunity.id)).to be(true)
    end

    it "removes a new Opportunity the Email started" do
      opportunity = Opportunity.start!(stage: "prospect", cause: :email, email:)
      link(opportunity)
      subject = flag(opportunity, change_kind: :created)

      subject.undo!

      expect(Opportunity.exists?(opportunity.id)).to be(false)
      expect(Flag.exists?(subject.id)).to be(false)
    end

    it "keeps a new Opportunity that other Emails have reached since, without this Email" do
      opportunity = Opportunity.start!(stage: "prospect", cause: :email, email:)
      link(opportunity)
      OpportunityEmail.create!(opportunity:, email: Email.create!(email_attributes))

      flag(opportunity, change_kind: :created).undo!

      expect(opportunity.reload.emails).not_to include(email)
    end

    it "takes a new Company off the Opportunity and removes it when nothing else uses it" do
      opportunity = Opportunity.start!(company: northwind)
      link(opportunity)

      flag(northwind, change_kind: :created, reason: :new_company, after_value: "Northwind Freight").undo!

      expect(opportunity.reload.company).to be_nil
      expect(Company.exists?(northwind.id)).to be(false)
    end

    it "keeps a new Company that another Opportunity uses" do
      opportunity = Opportunity.start!(company: northwind)
      link(opportunity)
      other = Opportunity.start!(company: northwind)
      subject = flag(northwind, change_kind: :created, reason: :new_company)

      subject.undo!

      expect(opportunity.reload.company).to be_nil
      expect(other.reload.company).to eq(northwind)
      expect(subject.reload).to be_undone
    end

    it "removes a new Interview the Email added" do
      opportunity = Opportunity.start!(stage: "interviewing")
      interview = opportunity.interviews.create!(kind: :phone_screen, status: :proposed)
      subject = flag(interview, change_kind: :created)

      subject.undo!

      expect(Interview.exists?(interview.id)).to be(false)
      expect(Opportunity.exists?(opportunity.id)).to be(true)
    end

    it "refuses to undo an Email's update to a known Interview" do
      opportunity = Opportunity.start!(stage: "interviewing")
      interview = opportunity.interviews.create!(kind: :phone_screen, status: :proposed)
      subject = flag(interview)

      expect { subject.undo! }.to raise_error(Flag::CannotUndo)
      expect(Interview.exists?(interview.id)).to be(true)
      expect(subject.reload).to be_open
    end
  end

  describe "#opportunity" do
    it "is the Opportunity the Email gave a new Company to" do
      Opportunity.start!(company: northwind)
      opportunity = Opportunity.start!(company: northwind)
      link(opportunity)

      expect(flag(northwind, change_kind: :created, reason: :new_company).opportunity).to eq(opportunity)
    end

    it "is an Interview's own Opportunity" do
      opportunity = Opportunity.start!(stage: "interviewing")
      interview = opportunity.interviews.create!(kind: :technical, status: :proposed)

      expect(flag(interview, change_kind: :created).opportunity).to eq(opportunity)
    end
  end
end
