require "rails_helper"

# Contact profiles spec, sections 4 and 8: a paste or This is them naming another Contact's Contact
# profile merges the two automatically, or asks "This is already {other Contact}. Merge them?" of a
# pair called not the same; and "LinkedIn profile" in the Contact merge picker. The one request spec that checks this feature's exact text and links.
RSpec.describe "Contact merges with Contact profiles", type: :request do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Northwind Freight") }
  let(:opportunity) { Opportunity.start!(stage: "interviewing", company:) }
  let(:contact) { Contact.create!(name: "Avery Blake", employer: company) }
  let(:avery_xu) { Contact.create!(name: "Avery Xu", employer: company) }
  let(:from_page) { { "HTTP_REFERER" => opportunity_path(opportunity) } }
  let(:url) { "https://www.linkedin.com/in/fixture-1" }
  let!(:xu_profile) { profile_for(avery_xu, "fixture-1") }

  before do
    apify_setting
    Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ contact ])
    clear_enqueued_jobs
  end

  def profile_for(who, slug)
    who.create_profile!(linkedin_url: "https://www.linkedin.com/in/#{slug}", slug:, status: :found,
                        name: who.name, raw: apify_record("a-full-profile"))
  end

  def person
    get opportunity_path(opportunity)
    Nokogiri::HTML(response.body).css(".ir-person").find { _1.text.include?(contact.name) }
  end

  describe "a paste of another Contact's Contact profile" do
    it "merges the two on their own, with a Flag, and says so" do
      post contact_profile_path(contact), params: { linkedin_url: "linkedin.com/in/fixture-1/" }, headers: from_page

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(flash[:notice]).to eq("Merged Avery Blake with Avery Xu: they have the same LinkedIn profile. " \
                                   "If they are two people, undo it from the Review list.")
      expect(contact.reload.merged_into).to eq(avery_xu)
      expect(avery_xu.reload.profile).to eq(xu_profile)
      expect(Flag.sole).to have_attributes(record: Merge.sole, change_kind: "merged", reason: "automatic_merge")
      expect(LookUpContactProfileJob).not_to have_been_enqueued
    end

    it "still asks \"This is already {other Contact}. Merge them?\" of two once merged and undone, " \
       "with Yes opening the merge picker and No leaving the Possible matches" do
      HandMerge.new(avery_xu, contact).merge!.undo!
      contact.create_linkedin_search!(status: :found, first_name: "Avery", last_name: "Blake")
      contact.possible_matches.create!(linkedin_url: url, slug: "fixture-1")
      post contact_profile_path(contact), params: { linkedin_url: url }, headers: from_page

      expect(contact.reload.profile).to be_nil
      expect(contact.merged_into).to be_nil
      shown = person
      offer = shown.at_css(".lp-merge")
      expect(offer.at_css("p").text.squish).to eq("This is already Avery Xu. Merge them?")
      links = offer.css("a").map { [ _1.text.squish, _1["href"] ] }
      expect(links).to eq([ [ "Merge them", new_contact_merge_path(contact, other_id: avery_xu.id, profile_id: xu_profile.id, from: opportunity.id) ] ])
      expect(offer.css("button").map { [ _1.text.squish, _1["type"], _1["data-action"] ] }).to eq([ [ "Not now", "button", "dismiss#dismiss" ] ])
      expect(offer.at_css("a")["data-turbo-frame"]).to eq("merge_dialog")
      expect(shown.css(".pm-list li").size).to eq(1)
      expect(contact.reload.possible_matches.count).to eq(1)
    end
  end

  describe "the confirm screen" do
    it "shows the settled Contact profile with no question, and keeps it whatever is posted" do
      own = profile_for(contact, "fixture-2")

      get new_contact_merge_path(contact, other_id: avery_xu.id, profile_id: xu_profile.id, from: opportunity.id)

      page = Nokogiri::HTML(response.body)
      row = page.css(".mg-stage").find { _1.at_css(".mg-label").text == "LinkedIn profile" }
      expect(row.text.squish).to eq("LinkedIn profile Avery Xu · linkedin.com/in/fixture-1 · the one you confirmed")
      expect(page.css(".mg-profile")).to be_empty
      expect(page.at_css("input[name=profile_id]")["value"]).to eq(xu_profile.id.to_s)

      post contact_merge_path(contact), params: { other_id: avery_xu.id, profile_id: xu_profile.id, from: opportunity.id,
                                                  picks: { "profile" => "kept" } }

      expect(response).to redirect_to(opportunity_path(opportunity))
      expect(contact.reload.profile).to eq(xu_profile)
      expect(ContactProfile.exists?(own.id)).to be(false)
    end

    it "asks which is theirs when both have a different confirmed one, the kept side's picked" do
      profile_for(contact, "fixture-2")

      get new_contact_merge_path(contact, other_id: avery_xu.id)

      tiles = Nokogiri::HTML(response.body).css(".mg-profile input[name=profile_id]").map { [ _1["checked"].present?, _1.parent.text.squish ] }
      expect(tiles).to eq([ [ true, "Avery Blake · linkedin.com/in/fixture-2" ],
                            [ false, "Avery Xu · linkedin.com/in/fixture-1" ] ])
    end
  end
end
