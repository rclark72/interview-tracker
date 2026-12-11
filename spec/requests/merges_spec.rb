require "rails_helper"

# The hand merge's confirm screen and what merging leaves (docs/adr/0004-every-merge-automatic-and-undoable.md):
# the one request spec that checks this feature's exact text and links.
RSpec.describe "Hand merges", type: :request do
  let(:quarry) { Company.create!(name: "Quarry Labs") }

  describe "the confirm screen" do
    let(:harbor) { Agency.create!(name: "Harborline Talent") }
    let!(:kept) do
      Opportunity.start!(stage: "screening", company: quarry, role_title: "Platform Engineering Lead")
                 .tap { _1.edit_by_hand!(:role_location, "Berlin") }
    end
    let!(:other) do
      Opportunity.start!(stage: "applied", company: quarry, agency: harbor, role_title: "Platform Lead",
                         role_location: "Hamburg", role_compensation: "€120k")
    end

    def texts(nodes) = nodes.map { _1.text.squish }

    it "shows which one carries on, what it takes from the other, and which conflicts become Suggested changes" do
      get new_opportunity_merge_path(other, other_id: kept.id)

      page = Nokogiri::HTML(response.body)
      expect(page.at_css("h2").text.squish).to eq("Merge two Opportunities")
      expect(page.css(".mg-col").map { [ _1.at_css(".role").text, _1.css(".row").last.text.squish ] })
        .to eq([ [ "Platform Engineering Lead", "Screening Carries on" ], [ "Platform Lead", "Applied goes into it" ] ])
      expect(page.at_css(".mg-stage").text.squish).to eq("Stage Screening · the furthest along, always kept")
      filled = page.at_css(".mg-filled")
      expect(filled.at_css("h3").text.squish).to eq("Filled in from Quarry Labs · Platform Lead")
      expect(texts(filled.css("li"))).to eq([ "Agency Harborline Talent", "Compensation €120k" ])
      suggested = page.at_css(".mg-suggested")
      expect(suggested.at_css("h3").text.squish).to eq("Kept, with the other value as a Suggested change")
      expect(texts(suggested.css("li"))).to eq([ "Title Platform Engineering Lead · suggests Platform Lead",
                                                 "Location Berlin locked · suggests Hamburg" ])
      expect(page.css("input[type=radio]")).to be_empty
      expect(page.at_css(".mg-foot").text.squish)
        .to eq("The merge keeps every Email, Interview, Participant, Stage change and Follow-up from both. Back Merge")
    end

    it "merges with no picks, leaving each conflict as a Suggested change that shows where it came from" do
      post opportunity_merge_path(other), params: { other_id: kept.id, picks: { "role_title" => "other" } }

      expect(response).to redirect_to(opportunity_path(kept))
      expect(other.reload.merged_into).to eq(kept)
      expect(kept.reload).to have_attributes(stage: "screening", agency: harbor, role_title: "Platform Engineering Lead",
                                             role_location: "Berlin", role_compensation: "€120k")
      expect(kept.suggested_changes.open.map { [ _1.field_name, _1.proposed_value ] })
        .to contain_exactly([ "role_title", "Platform Lead" ], [ "role_location", "Hamburg" ])

      get opportunity_path(kept)
      under_title = Nokogiri::HTML(response.body).at_css("#field-role_title .sug")
      expect(under_title.text.squish).to eq("The Merge brought Platform Lead (merged with Quarry Labs · Platform Lead) use it · keep mine")

      get root_path(review: "open")
      item = Nokogiri::HTML(response.body).css("#review-list .ri").find { _1.text.include?("Title:") }
      expect(item.at_css(".sm").text.squish).to eq("Quarry Labs · Platform Engineering Lead · Merged with Quarry Labs · Platform Lead")
      expect(item.css("div")[1].text.squish).to eq("Title: Platform Engineering Lead → Platform Lead")
    end

    it "asks which Contact profile is theirs when both Contacts have a different confirmed one, and keeps the one picked" do
      apify_setting
      jo = Contact.create!(name: "Jo Park")
      joanna = Contact.create!(name: "Joanna Park")
      own = jo.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found, name: "Jo Park")
      theirs = joanna.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2", status: :found, name: "Joanna Park")

      get new_contact_merge_path(jo, other_id: joanna.id)

      question = Nokogiri::HTML(response.body).at_css(".mg-profile")
      expect(question.at_css("h3").text.squish).to eq("Which LinkedIn profile is theirs?")
      expect(question.css("label").map { [ _1.text.squish, _1.at_css("input")["name"], _1.at_css("input")["value"], _1.at_css("input")["checked"].present? ] })
        .to eq([ [ "Jo Park · linkedin.com/in/fixture-1", "profile_id", own.id.to_s, true ],
                 [ "Joanna Park · linkedin.com/in/fixture-2", "profile_id", theirs.id.to_s, false ] ])
      expect(question.at_css("p").text.squish).to eq("The other is thrown away as not them.")

      post contact_merge_path(jo), params: { other_id: joanna.id, profile_id: theirs.id }

      expect(jo.reload.profile).to eq(theirs)
      expect(ContactProfile.exists?(own.id)).to be(false)
      expect(SuggestedChange.sole).to have_attributes(record: jo, field_name: "name", proposed_value: "Joanna Park")
    end
  end

  describe "Suggested changes a Merge leaves, under their field" do
    let(:opportunity) { Opportunity.start!(stage: "applied", company: quarry, role_title: "Platform Lead") }

    def under(selector) = Nokogiri::HTML(response.body).css("#{selector} .sug").map { _1.text.squish }

    it "shows a Company's name from the Merge under the Company name" do
      freight = Company.create!(name: "Quarry Labs GmbH")
      HandMerge.new(quarry, freight).merge!

      get opportunity_path(opportunity)

      expect(under("#company-name"))
        .to eq([ "The Merge brought Quarry Labs GmbH (merged with Quarry Labs GmbH) use it · keep mine" ])
    end

    it "shows an Opportunity's other Company from the Merge under the Company name" do
      other = Opportunity.start!(stage: "applied", company: Company.create!(name: "Northwind"), role_title: "Platform Lead")
      HandMerge.new(opportunity, other).merge!

      get opportunity_path(opportunity)

      expect(under("#company-name"))
        .to eq([ "The Merge brought Northwind (merged with Northwind · Platform Lead) use it · keep mine" ])
    end

    it "shows an Agency's name from the Merge under the Agency" do
      hays = Agency.create!(name: "Hays")
      opportunity.update!(agency: hays)
      HandMerge.new(hays, Agency.create!(name: "Hays Recruitment")).merge!

      get opportunity_path(opportunity)

      expect(under("body"))
        .to eq([ "The Merge brought Hays Recruitment (merged with Hays Recruitment) use it · keep mine" ])
    end

    it "shows a Contact's name from the Merge under their name in People" do
      jo = Contact.create!(name: "Jo Park")
      joanna = Contact.create!(name: "Joanna Park")
      opportunity.participants.create!(contact: jo, part: :recruiter)
      HandMerge.new(jo, joanna).merge!

      get opportunity_path(opportunity)

      expect(under(".pl-person"))
        .to eq([ "The Merge brought Joanna Park (merged with Joanna Park) use it · keep mine" ])
    end

    it "shows the newest from an Email and the newest from a Merge when both are open on one field" do
      email = Email.create!(email_attributes(subject: "Your interview"))
      opportunity.suggested_changes.create!(field_name: "role_title", proposed_value: "Platform Manager", email:)
      opportunity.suggested_changes.create!(field_name: "role_title", proposed_value: "Platform Director", email:)
      HandMerge.new(opportunity, Opportunity.start!(stage: "applied", company: quarry, role_title: "Lead, Platform")).merge!

      get opportunity_path(opportunity)

      expect(under("#field-role_title")).to eq([
        "Email says Platform Director (Your interview) use it · keep mine",
        "The Merge brought Lead, Platform (merged with Quarry Labs · Lead, Platform) use it · keep mine"
      ])
    end
  end

  it "merges when nothing differs, so no field is picked" do
    kept = Opportunity.start!(stage: "applied", company: quarry)
    other = Opportunity.start!(stage: "applied", company: quarry)

    post opportunity_merge_path(kept), params: { other_id: other.id }

    expect(response).to redirect_to(opportunity_path(kept))
    expect(other.reload.merged_into).to eq(kept)
  end

  it "merges a Contact known only by an email address into one known only by name, keeping the name" do
    kept = Contact.create!(name: "Jo Park")
    other = Contact.new.tap { _1.add_address("jo@quarry.example") }.tap(&:save!)

    post contact_merge_path(kept), params: { other_id: other.id }

    expect(response).to redirect_to(root_path)
    expect(kept.reload.name).to eq("Jo Park")
    expect(kept.addresses.map(&:address)).to eq([ "jo@quarry.example" ])
    expect(SuggestedChange.count).to eq(0)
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
