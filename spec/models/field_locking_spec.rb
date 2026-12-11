require "rails_helper"

RSpec.describe "Locked fields and Suggested changes" do
  let(:opportunity) { Opportunity.start!(stage: "applied", role_title: "Staff Engineer", role_location: "Boston") }
  let(:email) { Email.create!(email_attributes(subject: "Role update")) }

  it "locks a field edited by hand, once, and unlocks it" do
    opportunity.edit_by_hand!(:role_location, "Remote")
    opportunity.edit_by_hand!(:role_location, "Remote, US")

    expect(opportunity.reload).to have_attributes(role_location: "Remote, US", locked_field_names: [ "role_location" ])

    opportunity.unlock_field!(:role_location)

    expect(opportunity.reload.locked_field?(:role_location)).to be(false)
    expect(opportunity.role_location).to eq("Remote, US")
  end

  it "only lets the owner edit the Role fields and the offer note by hand" do
    expect { opportunity.edit_by_hand!(:stage, "offer") }.to raise_error(LockableFields::FieldNotEditable)
    expect(opportunity.reload.stage).to eq("applied")
  end

  it "uses a Suggested change, keeping the field locked" do
    opportunity.edit_by_hand!(:role_location, "Remote")
    change = SuggestedChange.create!(record: opportunity, field_name: "role_location", proposed_value: "Hybrid, Boston", email:)

    expect(opportunity.reload.open_suggested_changes_for(:role_location)).to eq([ change ])
    change.use!

    expect(opportunity.reload).to have_attributes(role_location: "Hybrid, Boston", locked_field_names: [ "role_location" ])
    expect(opportunity.open_suggested_changes_for(:role_location)).to be_empty
  end

  it "keeps the owner's value" do
    change = SuggestedChange.create!(record: opportunity, field_name: "role_location", proposed_value: "Hybrid", email:)

    change.keep!

    expect(change.reload).to be_kept
    expect(opportunity.reload.role_location).to eq("Boston")
  end

  it "refuses a Suggested change for a field the record doesn't have" do
    change = SuggestedChange.new(record: opportunity, field_name: "salary", proposed_value: "1", email:)

    expect(change).not_to be_valid
    expect(change.errors[:field_name]).to include("is not a field of Opportunity")
  end
end
