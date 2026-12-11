require "rails_helper"

# Merge suggestions on the Review list for every kind: Opportunities, Companies, Agencies and
# Contacts, each with Merge… and Not the same (docs/adr/0004-every-merge-automatic-and-undoable.md).
RSpec.describe "Merge suggestions", type: :request do
  let(:acme) { Company.create!(name: "Acme") }
  # The tracker is never empty, which would open the welcome instead of the Review list.
  let!(:platform) { Opportunity.start!(stage: "applied", company: acme, role_title: "Platform Engineer") }

  def item(suggestion)
    get root_path(review: "open")
    Nokogiri::HTML(response.body).at_css("#drawer-#{ActionView::RecordIdentifier.dom_id(suggestion)}")
  end

  def merge_link(item) = item.at_css("a:contains('Merge…')")["href"]
  def not_the_same_form(item) = item.at_css("form:has(button:contains('Not the same'))")

  it "shows two Opportunities with links to each, the reason, Merge… and Not the same" do
    other = Opportunity.start!(stage: "applied", company: acme, role_title: "Platform Engineer II")
    suggestion = MergeSuggestion.suggest!(platform, other, reason: :similar_role)

    shown = item(suggestion)

    expect(shown.text.squish).to eq("Acme · Platform Engineer and Acme · Platform Engineer II " \
                                    "Same Company, similar Role titles Merge… Not the same")
    expect(shown.css("a").map { _1["href"] }.first(2)).to eq([ opportunity_path(platform), opportunity_path(other) ])
    expect(merge_link(shown)).to eq(new_opportunity_merge_path(platform, other_id: other.id))
    expect(not_the_same_form(shown)["action"]).to eq(merge_suggestion_path(suggestion))
  end

  it "shows two Companies by name, with the reason, Merge… and Not the same" do
    robotics = Company.create!(name: "Acme Robotics")
    suggestion = MergeSuggestion.sole

    shown = item(suggestion)

    expect(shown.text.squish).to eq("Companies: Acme and Acme Robotics " \
                                    "Close names: every word of one is in the other Merge… Not the same")
    expect(merge_link(shown)).to eq(new_company_merge_path(acme, other_id: robotics.id))
    expect(not_the_same_form(shown)["action"]).to eq(merge_suggestion_path(suggestion))
  end

  it "shows two Agencies by name, with the reason, Merge… and Not the same" do
    hays = Agency.create!(name: "Hays")
    recruitment = Agency.create!(name: "Hays Recruitment")

    shown = item(MergeSuggestion.sole)

    expect(shown.text.squish).to eq("Agencies: Hays and Hays Recruitment " \
                                    "Close names: every word of one is in the other Merge… Not the same")
    expect(merge_link(shown)).to eq(new_agency_merge_path(hays, other_id: recruitment.id))
  end

  it "shows two Contacts at their Company, each with their own address, the reason, Merge… and Not the same" do
    sarah = Contact.new(name: "Sarah", employer: acme).tap { _1.add_address("sarah@acme.example") }.tap(&:save!)
    chen = Contact.create!(name: "Sarah Chen", employer: acme)

    shown = item(MergeSuggestion.sole)

    expect(shown.text.squish).to eq("Contacts at Acme: Sarah (sarah@acme.example) and Sarah Chen " \
                                    "Same first name, and one is known by first name only Merge… Not the same")
    expect(merge_link(shown)).to eq(new_contact_merge_path(sarah, other_id: chen.id))
  end

  it "shows two Contacts with the same name and different confirmed Contact profiles, with the reason" do
    first = Contact.create!(name: "Jo Park", employer: acme)
    first.create_profile!(linkedin_url: "https://www.linkedin.com/in/jo-park", slug: "jo-park", status: :found)
    second = Contact.create!(name: "Jo Park")
    second.create_profile!(linkedin_url: "https://www.linkedin.com/in/jo-park-2", slug: "jo-park-2", status: :found)
    second.update!(employer: acme)

    shown = item(MergeSuggestion.sole)

    expect(shown.text.squish).to eq("Contacts at Acme: Jo Park and Jo Park " \
                                    "Same name, but each has a different confirmed Contact profile Merge… Not the same")
    expect(merge_link(shown)).to eq(new_contact_merge_path(first, other_id: second.id))
  end

  it "keeps two Contacts apart for good on Not the same" do
    Contact.create!(name: "Sarah", employer: acme)
    Contact.create!(name: "Sarah Chen", employer: acme)
    suggestion = MergeSuggestion.sole

    patch merge_suggestion_path(suggestion), params: { decision: "not_same", from: "review_list" }

    expect(response).to redirect_to(root_path(review: "open"))
    expect(suggestion.reload).to be_not_same
    expect(Merge.not_same?(*suggestion.records)).to be(true)
  end

  it "merges two Agencies from Merge…, and the pair's suggestion is answered" do
    hays = Agency.create!(name: "Hays")
    recruitment = Agency.create!(name: "Hays Recruitment")
    platform.update!(agency: recruitment)

    get new_agency_merge_path(hays, other_id: recruitment.id)
    expect(response).to have_http_status(:ok)

    post agency_merge_path(hays), params: { other_id: recruitment.id }

    expect(recruitment.reload.merged_into).to eq(hays)
    expect(platform.reload.agency).to eq(hays)
    expect(MergeSuggestion.sole).to be_merged
    expect(SuggestedChange.sole).to have_attributes(record: hays, field_name: "name", proposed_value: "Hays Recruitment")
  end
end
