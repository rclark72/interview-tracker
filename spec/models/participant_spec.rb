require "rails_helper"

RSpec.describe Participant do
  it "lists parts in the order Recruiter, Hiring manager, Interviewer, whatever order they were added in" do
    opportunity = Opportunity.start!(stage: "interviewing")
    contact = Contact.create!(name: "Wei Chen")
    interviewer = Participant.create!(contact:, opportunity:, part: :interviewer)
    hiring_manager = Participant.create!(contact:, opportunity:, part: :hiring_manager)
    recruiter = Participant.create!(contact:, opportunity:, part: :recruiter)

    expect(opportunity.participants.in_part_order).to eq([ recruiter, hiring_manager, interviewer ])
  end

  describe "parts set by hand" do
    let(:opportunity) { Opportunity.start!(stage: "screening") }
    let(:jo) { Contact.create!(name: "Jo Recruiter") }

    it "gives the Contact exactly the parts picked, locked, and unlocks them again" do
      opportunity.participants.create!(contact: jo, part: :interviewer)

      opportunity.set_parts_by_hand!(jo, %w[recruiter hiring_manager])

      expect(opportunity.participants.reload.map(&:part)).to contain_exactly("recruiter", "hiring_manager")
      expect(Participant.locked?(contact: jo, opportunity:)).to be(true)

      opportunity.unlock_parts!(jo)

      expect(Participant.locked?(contact: jo, opportunity:)).to be(false)
      expect(opportunity.participants.reload.map(&:part)).to contain_exactly("recruiter", "hiring_manager")
    end

    it "keeps at least one part, and leaves the parts as they were otherwise" do
      opportunity.participants.create!(contact: jo, part: :interviewer)

      expect { opportunity.set_parts_by_hand!(jo, [ "", "boss" ]) }.to raise_error(ArgumentError)
      expect(opportunity.participants.reload.map(&:part)).to eq([ "interviewer" ])
    end

    it "leaves the Contact's parts on other Opportunities alone" do
      other = Opportunity.start!(stage: "applied")
      opportunity.participants.create!(contact: jo, part: :interviewer)
      other.participants.create!(contact: jo, part: :interviewer)

      opportunity.set_parts_by_hand!(jo, [ "recruiter" ])

      expect(other.participants.reload).to contain_exactly(have_attributes(part: "interviewer", by_hand: false))
    end
  end
end
