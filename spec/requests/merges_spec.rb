require "rails_helper"

RSpec.describe "Hand merges", type: :request do
  let(:quarry) { Company.create!(name: "Quarry Labs") }

  it "merges when nothing differs, so no field is picked" do
    kept = Opportunity.start!(stage: "applied", company: quarry)
    other = Opportunity.start!(stage: "applied", company: quarry)

    post opportunity_merge_path(kept), params: { other_id: other.id }

    expect(response).to redirect_to(opportunity_path(kept))
    expect(other.reload.merged_into).to eq(kept)
  end

  it "ignores picks for fields that cannot be merged" do
    kept = Contact.create!(name: "Jo Park")
    other = Contact.create!(name: "Joanna Park")

    post contact_merge_path(kept), params: { other_id: other.id, picks: { "name" => "other", "id" => "other" } }

    expect(response).to redirect_to(root_path)
    expect(kept.reload.name).to eq("Joanna Park")
  end

  it "merges a Contact known only by name into one known only by an email address, taking the blank name" do
    kept = Contact.create!(name: "Jo Park")
    other = Contact.new.tap { _1.add_address("jo@quarry.example") }.tap(&:save!)

    post contact_merge_path(kept), params: { other_id: other.id, picks: { "name" => "other" } }

    expect(response).to redirect_to(root_path)
    expect(kept.reload.name).to be_nil
    expect(kept.addresses.map(&:address)).to eq([ "jo@quarry.example" ])
  end

  it "never offers an Opportunity already merged away" do
    kept = Opportunity.start!(company: quarry)
    gone = Opportunity.start!(company: quarry)
    HandMerge.new(kept, gone).merge!

    get new_opportunity_merge_path(kept, other_id: gone.id)

    expect(response).to have_http_status(:not_found)
  end

  it "never offers a Company or Contact already merged away" do
    Opportunity.start!(company: quarry)
    kept = Company.create!(name: "Quarry")
    HandMerge.new(kept, quarry).merge!
    jo = Contact.create!(name: "Jo Park")
    gone = Contact.create!(name: "Jo Park")
    HandMerge.new(jo, gone).merge!

    get new_company_merge_path(kept, other_id: quarry.id)
    expect(response).to have_http_status(:not_found)
    get new_contact_merge_path(jo, other_id: gone.id)
    expect(response).to have_http_status(:not_found)
  end
end
