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
end
