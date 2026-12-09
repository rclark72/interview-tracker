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

  it "keeps any kind of Interview under Screening until the Opportunity reaches Interviewing" do
    opportunity = Opportunity.start!(stage: :screening, company: acme)
    ai_screen = Interview.create!(opportunity:, kind: :other, status: :proposed)

    expect(interviews_at(opportunity, "screening")).to eq([ ai_screen ])
    expect(interviews_at(opportunity, "interviewing")).to be_empty
  end

  it "moves the Interviews past the screen under Interviewing once the Opportunity gets there" do
    opportunity = Opportunity.start!(stage: :screening, company: acme)
    screen = Interview.create!(opportunity:, kind: :phone_screen, status: :done, starts_at: 2.days.ago)
    technical = Interview.create!(opportunity:, kind: :technical, status: :proposed)
    StageChanges.by_hand!(opportunity, "interviewing")

    expect(interviews_at(opportunity.reload, "screening")).to eq([ screen ])
    expect(interviews_at(opportunity, "interviewing")).to eq([ technical ])
  end

  it "uses the furthest Stage reached for a closed Opportunity" do
    opportunity = Opportunity.start!(stage: :screening, company: acme)
    ai_screen = Interview.create!(opportunity:, kind: :other, status: :done, starts_at: 2.days.ago)
    StageChanges.by_hand!(opportunity, "rejected")

    expect(interviews_at(opportunity.reload, "screening")).to eq([ ai_screen ])
  end
end
