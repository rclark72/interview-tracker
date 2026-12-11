require "rails_helper"

# An Automatic merge of two Contacts (docs/adr/0004-every-merge-automatic-and-undoable.md;
# contact profiles spec, section 8): its Flag on the Review list and on the page of the latest
# Opportunity they take part in, and what a paste that made one says. The one request spec that
# checks its exact text.
RSpec.describe "Automatic merges of Contacts", type: :request do
  let(:acme) { Company.create!(name: "Acme") }
  let(:opportunity) { Opportunity.start!(stage: "screening", company: acme, role_title: "Staff Engineer") }
  let!(:jo) { Contact.create!(name: "Jo Park", employer: acme).tap { Participant.create!(contact: _1, opportunity:, part: :recruiter) } }
  let!(:second) do
    Contact.new(name: "Jo Park", employer: acme).tap do |contact|
      contact.add_address("jpark@acme.example")
      contact.save!
    end
  end

  def flag_line(html) = Nokogiri::HTML(html).css(".ri").find { _1.at_css("b")&.text&.start_with?("Merged") }

  it "shows its Flag on the Review list and on the page of an Opportunity they take part in" do
    expect(second.reload.merged_into).to eq(jo)

    get root_path(review: "open")
    line = flag_line(response.body)
    expect(line.at_css("b").text).to eq("Merged with Jo Park · jpark@acme.example, who was the same Contact")
    expect(line.at_css(".badge").text).to eq("merged automatically")
    expect(line.at_css("a")["href"]).to eq(opportunity_path(opportunity))

    get opportunity_path(opportunity)
    expect(flag_line(response.body).at_css("b").text).to eq("Merged with Jo Park · jpark@acme.example, who was the same Contact")
  end

  it "splits the two apart when its Flag is undone" do
    patch flag_path(Flag.sole), params: { decision: "undo" }

    expect(response).to redirect_to(opportunity_path(opportunity))
    expect(second.reload.merged_into).to be_nil
    expect(second.addresses.map(&:address)).to eq([ "jpark@acme.example" ])
    expect(Flag.sole).to be_undone
  end

  it "says so when a paste of another Contact's Contact profile merged the two" do
    apify_setting
    Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ jo ])
    avery = Contact.create!(name: "Avery Xu", employer: acme)
    avery.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found)

    post contact_profile_path(jo), params: { linkedin_url: "linkedin.com/in/fixture-1/" },
                                   headers: { "HTTP_REFERER" => opportunity_path(opportunity) }

    expect(flash[:notice]).to eq("Merged Avery Xu with Jo Park: they have the same LinkedIn profile. " \
                                 "If they are two people, undo it from the Review list.")
  end
end
