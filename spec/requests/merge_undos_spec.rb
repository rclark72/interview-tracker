require "rails_helper"

# "Merged with X · Undo" in the history of the record that carried on, for every Merge
# (docs/adr/0004-every-merge-automatic-and-undoable.md).
RSpec.describe "Undoing a Merge", type: :request do
  let(:quarry) { Company.create!(name: "Quarry Labs") }
  let!(:kept) { Opportunity.start!(stage: "screening", company: quarry, role_title: "Staff Engineer") }

  it "shows a hand merge of two Opportunities in the kept one's history, and undoes it from there" do
    other = Opportunity.start!(stage: "applied", company: quarry, role_title: "Platform Lead")
    HandMerge.new(kept, other).merge!

    get opportunity_path(kept)

    page = Nokogiri::HTML(response.body)
    entry = page.at_css("#timeline-heading + ul li:contains('Merged with')")
    expect(entry.text.squish).to include("Merged with Quarry Labs · Platform Lead · Undo")
    expect(entry.at_css("form")["action"]).to eq(merge_undo_path(Merge.sole))

    post merge_undo_path(Merge.sole), headers: { "HTTP_REFERER" => opportunity_url(kept) }

    expect(response).to redirect_to(opportunity_url(kept))
    expect(other.reload.merged_into).to be_nil
    expect(Merge.sole).to be_undone
  end

  it "undoes a hand merge of two Companies from the history of an Opportunity at the kept one" do
    other = Company.create!(name: "Quarry")
    elsewhere = Opportunity.start!(company: other, role_title: "Data Engineer")
    HandMerge.new(quarry, other).merge!

    get opportunity_path(kept)
    expect(response.body).to include("Merged with Quarry ·")

    post merge_undo_path(Merge.sole)

    expect(other.reload.merged_into).to be_nil
    expect(elsewhere.reload.company).to eq(other)
  end

  it "undoes a hand merge of two Contacts from the history of an Opportunity they take part in" do
    jo = Contact.create!(name: "Jo Park").tap { kept.participants.create!(contact: _1, part: :recruiter) }
    joanna = Contact.new.tap { _1.add_address("joanna@gmail.example") }.tap(&:save!)
    HandMerge.new(jo, joanna).merge!

    get opportunity_path(kept)
    expect(response.body).to include("Merged with joanna@gmail.example ·")

    post merge_undo_path(Merge.sole)

    expect(joanna.reload.merged_into).to be_nil
    expect(Contact.for_address("joanna@gmail.example")).to eq(joanna)
  end

  it "undoes an Automatic merge from the history, which answers its Flag too" do
    other = Opportunity.start!(stage: "applied", company: quarry, role_title: "Staff Engineer")
    AutomaticMerge.merge_if_sure!(kept, other, revealed: false)

    post merge_undo_path(Merge.sole)

    expect(other.reload.merged_into).to be_nil
    expect(Flag.sole).to be_undone
  end

  it "says why when the Merge can't be undone any more" do
    other = Opportunity.start!(stage: "applied", company: quarry)
    HandMerge.new(kept, other).merge!
    further = Opportunity.start!(stage: "interviewing", company: quarry)
    HandMerge.new(further, kept.reload).merge!

    post merge_undo_path(Merge.find_by!(other:))

    expect(flash[:alert]).to be_present
    expect(other.reload.merged_into).to eq(further)
  end
end
