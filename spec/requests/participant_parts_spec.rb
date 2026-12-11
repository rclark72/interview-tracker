require "rails_helper"

# The People list on the Opportunity page: one line per person with every part they have there,
# and the owner correcting a part email got wrong.
RSpec.describe "Parts in the People list", type: :request do
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company: Company.create!(name: "Quarry Labs")) }
  let(:jo) { Contact.create!(name: "Jo Rivera") }

  before do
    opportunity.participants.create!(contact: jo, part: :recruiter)
    opportunity.participants.create!(contact: jo, part: :interviewer)
  end

  it "shows a person once, with every part and one Merge link, and their parts once set by hand as locked" do
    get opportunity_path(opportunity)

    person = Nokogiri::HTML(response.body).css(".people .pl-person")
    expect(person.size).to eq(1)
    expect(person.at_css(".pl-name").text.squish).to eq("Jo Rivera Recruiter, Interviewer Merge…")
    expect(person.css("a[href='#{new_contact_merge_path(jo, from: opportunity.id)}']").size).to eq(1)
    expect(person.css("input[name='parts[]'][checked]").map { _1["value"] }).to eq(%w[recruiter interviewer])

    opportunity.set_parts_by_hand!(jo, [ "recruiter" ])
    get opportunity_path(opportunity)

    name = Nokogiri::HTML(response.body).at_css(".people .pl-name")
    expect(name.text.squish).to eq("Jo Rivera Recruiter locked Merge…")
    expect(name.at_css("form[action='#{opportunity_part_path(opportunity, jo)}'] button")["title"])
      .to eq("Locked: you set these parts. Click to unlock.")
  end

  it "sets the parts picked and locks them" do
    patch opportunity_part_path(opportunity, jo), params: { parts: [ "recruiter" ] }

    expect(response).to redirect_to(opportunity_path(opportunity))
    expect(flash[:notice]).to eq("Jo Rivera's parts saved and locked: email won't add others.")
    expect(opportunity.participants.reload).to contain_exactly(have_attributes(part: "recruiter", by_hand: true))
  end

  it "refuses to leave a person with no part" do
    patch opportunity_part_path(opportunity, jo), params: { parts: [] }

    expect(flash[:alert]).to eq("Pick at least one part for Jo Rivera.")
    expect(opportunity.participants.reload.map(&:part)).to contain_exactly("recruiter", "interviewer")
  end

  it "unlocks the parts" do
    opportunity.set_parts_by_hand!(jo, [ "recruiter" ])

    delete opportunity_part_path(opportunity, jo)

    expect(response).to redirect_to(opportunity_path(opportunity))
    expect(flash[:notice]).to eq("Jo Rivera's parts unlocked: email can add others again.")
    expect(Participant.locked?(contact: jo, opportunity:)).to be(false)
  end

  it "only changes the parts of someone taking part in that Opportunity" do
    stranger = Contact.create!(name: "Sam Stranger")

    patch opportunity_part_path(opportunity, stranger), params: { parts: [ "recruiter" ] }

    expect(response).to have_http_status(:not_found)
    expect(stranger.participants).to be_empty
  end
end
