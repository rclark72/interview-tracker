require "rails_helper"

RSpec.describe Contact do
  it "is known by name alone, by addresses, or both" do
    expect(Contact.new(name: "Jo")).to be_valid
    expect(Contact.new.tap { |contact| contact.add_address("jo@acme.example") }).to be_valid
    expect(Contact.new).not_to be_valid
  end

  it "is found by any of its addresses, whatever the case" do
    contact = Contact.new(name: "Jo")
    contact.add_address("jo@acme.example")
    contact.add_address("Jo.Smith@Gmail.com")
    contact.save!

    expect(Contact.for_address("jo.smith@gmail.com")).to eq(contact)
  end

  it "keeps a Company or Agency as a hint of who they work for" do
    agency = Agency.create!(name: "Placers")

    expect(Contact.create!(name: "Jo", employer: agency).employer).to eq(agency)
  end

  it "takes part in an Opportunity once per part" do
    contact = Contact.create!(name: "Jo")
    opportunity = Opportunity.start!(stage: :applied)
    Participant.create!(contact:, opportunity:, part: :recruiter)

    expect(Participant.new(contact:, opportunity:, part: :recruiter)).not_to be_valid
    expect(Participant.new(contact:, opportunity:, part: :interviewer)).to be_valid
    expect(Participant.new(contact:, opportunity:, part: :boss)).not_to be_valid
  end
end
