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

  it "lists those taking part in it who are on none of its Interviews" do
    opportunity = start(:applied)
    on_no_interview = Contact.create!(name: "Avery Blake")
    interviewed = Contact.create!(name: "Jo Park")
    recruiter = Contact.create!(name: "Sam Lee")
    Participant.create!(contact: on_no_interview, opportunity:, part: :hiring_manager)
    Participant.create!(contact: interviewed, opportunity:, part: :hiring_manager)
    Participant.create!(contact: recruiter, opportunity:, part: :recruiter)
    Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ interviewed ])

    expect(opportunity.people_on_no_interview).to contain_exactly(on_no_interview, recruiter)
  end

  it "holds Role fields with a known employment type" do
    opportunity = start(:applied)

    expect(opportunity.update(role_employment_type: "contract_to_hire")).to be(true)
    expect(opportunity).to be_role_contract_to_hire
    expect(opportunity.update(role_employment_type: "gig")).to be(false)
  end
end
