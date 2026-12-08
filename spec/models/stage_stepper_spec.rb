require "rails_helper"

RSpec.describe StageStepper do
  let(:acme) { Company.create!(name: "Acme") }

  def interviews_at(opportunity, stage)
    described_class.new(opportunity).steps.find { _1.stage == stage }.interviews
  end

  it "keeps a phone screen under Screening after the owner moves the Opportunity back from Interviewing" do
    opportunity = Opportunity.start!(stage: :interviewing, company: acme)
    screen = Interview.create!(opportunity:, kind: :phone_screen, status: :scheduled, starts_at: 1.day.from_now)
    StageChanges.by_hand!(opportunity, "screening")

    expect(interviews_at(opportunity.reload, "screening")).to eq([ screen ])
    expect(interviews_at(opportunity, "interviewing")).to be_empty
  end

  it "puts every other kind of Interview under Interviewing" do
    opportunity = Opportunity.start!(stage: :interviewing, company: acme)
    onsite = Interview.create!(opportunity:, kind: :onsite, status: :proposed)

    expect(interviews_at(opportunity, "interviewing")).to eq([ onsite ])
    expect(interviews_at(opportunity, "screening")).to be_empty
  end
end
