require "rails_helper"

RSpec.describe "Opportunity page", type: :system do
  include ActiveSupport::Testing::TimeHelpers

  let(:northwind) { Company.create!(name: "Northwind Freight") }
  let(:opportunity) do
    Opportunity.start!(stage: "screening", company: northwind, role_title: "Staff Engineer",
                       role_compensation: "$210k base")
  end

  def field(label)
    find(".fl dt", text: label, exact_text: true).find(:xpath, "following-sibling::dd[1]")
  end

  it "saves a Role field edited by hand and locks it" do
    visit opportunity_path(opportunity)
    within(field("Compensation")) do
      expect(page).to have_no_field("Compensation")
      find("button.val", text: "$210k base").click
      fill_in "Compensation", with: "$225k base"
      click_button "Save"
    end

    within(field("Compensation")) do
      expect(page).to have_text("$225k base")
      expect(page).to have_button("locked")
    end
    expect(opportunity.reload.role_compensation).to eq("$225k base")
    expect(opportunity.locked_field?(:role_compensation)).to be(true)
    expect(opportunity.locked_field?(:role_title)).to be(false)
  end

  it "unlocks a field when its padlock badge is clicked" do
    opportunity.edit_by_hand!(:role_compensation, "$225k base")

    visit opportunity_path(opportunity)
    within(field("Compensation")) { click_button "locked" }

    within(field("Compensation")) do
      expect(page).to have_text("$225k base")
      expect(page).to have_no_button("locked")
    end
    expect(opportunity.reload.locked_field?(:role_compensation)).to be(false)
  end

  context "with a Suggested change from an Email" do
    let(:email) { Email.create!(email_attributes(subject: "Your offer details", from_address: "priya@northwind.example")) }
    let!(:suggestion) do
      SuggestedChange.create!(record: opportunity, field_name: "role_compensation", proposed_value: "$240k base", email:)
    end

    before { opportunity.edit_by_hand!(:role_compensation, "$225k base") }

    it "shows it under its field and uses it" do
      visit opportunity_path(opportunity)
      within(field("Compensation")) do
        expect(page).to have_text("Email says $240k base").and have_text("Your offer details")
        click_button "use it"
      end

      within(field("Compensation")) do
        expect(page).to have_text("$240k base")
        expect(page).to have_no_text("Email says")
      end
      expect(opportunity.reload.role_compensation).to eq("$240k base")
      expect(suggestion.reload).to be_used
    end

    it "keeps the owner's value" do
      visit opportunity_path(opportunity)
      within(field("Compensation")) { click_button "keep mine" }

      within(field("Compensation")) do
        expect(page).to have_text("$225k base")
        expect(page).to have_no_text("Email says")
      end
      expect(opportunity.reload.role_compensation).to eq("$225k base")
      expect(suggestion.reload).to be_kept
    end
  end

  it "keeps closed Follow-ups in the timeline, with the Email that closed one by itself" do
    ask = Email.create!(email_attributes(subject: "Times for a call?", sent_at: Time.zone.local(2026, 12, 1, 9)))
    reply = Email.create!(email_attributes(subject: "Re: Times for a call?", direction: :sent,
                                           from_address: spec_inbox.address, sent_at: Time.zone.local(2026, 12, 2, 9)))
    opportunity.emails << ask << reply
    opportunity.follow_ups.create!(kind: :reply_owed, what: "Send times for a call", due_on: Date.new(2026, 12, 2),
                                   source: :email, email: ask)
               .close!(:done, reason: :reply_sent, email: reply, at: reply.sent_at)
    opportunity.follow_ups.add_by_hand!(what: "Send portfolio", due_on: nil).not_needed!
    opportunity.follow_ups.add_by_hand!(what: "Still to do", due_on: nil)

    visit opportunity_path(opportunity)

    within(".tl") do
      expect(page).to have_css("li", text: "Reply owed: Send times for a call done closed by Re: Times for a call?")
      expect(page).to have_link("Re: Times for a call?", href: "#email_#{reply.id}")
      expect(page).to have_css("li", text: "Own: Send portfolio not needed")
      expect(page).to have_no_text("Still to do")
    end
  end

  it "adds, closes and reopens Follow-ups by hand, and the card and week on Home follow along" do
    travel_to Time.zone.local(2026, 12, 8, 9) do
      home_card = -> { visit root_path; find(".card", text: "Staff Engineer") }
      overdue = -> { find(".week .wk-d.latecol") }
      add = lambda do |what, due|
        within("section", text: "What's next") do
          find("summary", text: "Add a follow-up").click
          fill_in "What", with: what
          fill_in "Due", with: due
          click_button "Add"
        end
        within("section", text: "What's next") { expect(page).to have_css("li", text: what) }
      end

      visit opportunity_path(opportunity)
      add.call("Send portfolio", "2026-12-10")
      expect(opportunity.follow_ups.sole).to have_attributes(kind: "own", source: "by_hand", state: "open",
                                                             due_on: Date.new(2026, 12, 10))
      expect(home_card.call).to have_css(".nl.you:not(.late)", text: "Send portfolio")
      expect(find(".week .wk-d", text: "Thu 10")).to have_css(".wk-i.you", text: "Send portfolio")

      click_link "Northwind Freight"
      add.call("Send references", "2026-12-07")
      expect(home_card.call).to have_css(".nl.you.late", text: "Send references")
      expect(overdue.call).to have_css(".wk-i.late", text: "Send references")

      click_link "Northwind Freight"
      within("section", text: "What's next") do
        within("li", text: "Send references") { click_button "Done" }
      end
      within("section", text: "What's next") { expect(page).to have_no_text("Send references") }
      expect(home_card.call).to have_css(".nl.you:not(.late)", text: "Send portfolio")
      expect(overdue.call).to have_no_css(".wk-i")

      click_link "Northwind Freight"
      within("section", text: "What's next") do
        within("li", text: "Send portfolio") { click_button "Not needed" }
      end
      within(".tl") { expect(page).to have_css("li", text: "Send portfolio") }
      expect(opportunity.follow_ups.order(:id).map(&:state)).to eq(%w[not_needed done])
      expect(home_card.call).to have_css(".nl.them")

      click_link "Northwind Freight"
      within(".tl li", text: "Send references") { click_button "Reopen" }
      within("section", text: "What's next") { expect(page).to have_css("li", text: "Send references") }
      expect(home_card.call).to have_css(".nl.you.late", text: "Send references")
      expect(overdue.call).to have_css(".wk-i.late", text: "Send references")
      expect(opportunity.follow_ups.order(:id).map(&:state)).to eq(%w[not_needed open])
    end
  end

  it "shows the Opportunity's Stage, Interviews, timeline and Company at a glance" do
    travel_to Time.zone.local(2026, 12, 8, 9) do
      harbor = Agency.create!(name: "Harborline Talent")
      northwind.add_domain("northwind.example") && northwind.save!
      opportunity = Opportunity.start!(stage: "applied", company: northwind, agency: harbor, role_title: "Staff Engineer",
                                       role_level: "Staff", role_remote: "Hybrid", at: Time.zone.local(2026, 11, 10))
      StageChanges.by_hand!(opportunity, "screening", at: Time.zone.local(2026, 11, 18))
      StageChanges.by_hand!(opportunity, "interviewing", at: Time.zone.local(2026, 11, 27))
      Interview.create!(opportunity:, kind: :phone_screen, status: :done, starts_at: Time.zone.local(2026, 11, 20, 10))
      Interview.create!(opportunity:, kind: :onsite, status: :scheduled, starts_at: Time.zone.local(2026, 12, 10, 13),
                        notes: "Four rounds, lunch included")
      Interview.create!(opportunity:, kind: :technical, status: :proposed)
      priya = Contact.create!(name: "Priya Shah")
      Participant.create!(contact: priya, opportunity:, part: :recruiter)
      email = Email.create!(email_attributes(subject: "Onsite invitation", from_address: "priya@northwind.example",
                                             sent_at: Time.zone.local(2026, 12, 1, 9)))
      opportunity.emails << email
      Opportunity.start!(stage: "applied", company: northwind, role_title: "Platform Lead")

      visit opportunity_path(opportunity)

      within(".hero") do
        expect(page).to have_css("h1", text: "Northwind Freight")
        expect(page).to have_text("Staff Engineer · Staff · Hybrid").and have_text("via Harborline Talent")
        expect(page).to have_select("Stage", selected: "Interviewing")
        expect(page).to have_link("Merge with…", href: new_opportunity_merge_path(opportunity))
      end
      within(".stepper") do
        expect(find(".step.past", text: "Applied")).to have_text("10 Nov")
        expect(find(".step.past", text: "Screening")).to have_text("18 Nov").and have_css(".rd.done", count: 1)
          .and have_css(".rd", count: 1)
        expect(find(".step.now", text: "Interviewing")).to have_text("27 Nov").and have_no_css(".rd.done")
          .and have_css(".rd.scheduled").and have_css(".rd.proposed")
        expect(find(".step.future", text: "Offer")).to have_no_text("Nov")
      end
      within(".rc", text: "Onsite") do
        expect(page).to have_text("Thu 10 Dec, 1:00 PM").and have_text("Four rounds, lunch included")
        expect(page).to have_link(".ics")
      end
      expect(find(".rc", text: "Technical")).to have_text("Proposed").and have_no_link(".ics")
      within(".tl") do
        entries = all("li").map(&:text)
        positions = [ "Onsite invitation", "Stage → Interviewing", "Phone screen", "Stage → Screening" ]
                    .map { |text| entries.index { _1.include?(text) } }
        expect(positions).to all(be_an(Integer))
        expect(positions).to eq(positions.sort)
        expect(entries).to include(a_string_including("Stage → Interviewing", "by you"))
        expect(entries).to include(a_string_including("Phone screen", "done"))
      end
      within(".company") do
        expect(page).to have_text("northwind.example")
        expect(page).to have_no_field("Your notes")
        expect(page).to have_text("Priya Shah").and have_text("Recruiter")
        expect(page).to have_link("Platform Lead")
      end
    end
  end

  it "numbers the Rounds without the cancelled Interviews, shows earlier times, and folds one into another" do
    travel_to Time.zone.local(2026, 12, 8, 9) do
      cancelled = Interview.create!(opportunity:, kind: :phone_screen, status: :cancelled, starts_at: Time.zone.local(2026, 12, 1, 13))
      screen = Interview.create!(opportunity:, kind: :phone_screen, status: :scheduled, starts_at: Time.zone.local(2026, 12, 4, 13))
      screen.update!(starts_at: Time.zone.local(2026, 12, 8, 13))
      copy = Interview.create!(opportunity:, kind: :other, status: :proposed)

      visit opportunity_path(opportunity)

      expect(find(".rc", text: "Phone screen", match: :first)).to have_no_text("Round")
      within(".rc.scheduled") do
        expect(page).to have_text("Round 1 · Scheduled").and have_css("s", text: "Fri 4 Dec, 1:00 PM")
      end
      within(".rc.proposed") do
        expect(page).to have_text("Round 2 · Proposed")
        find("summary", text: "Same as…").click
        select "Phone screen · scheduled · Tue 8 Dec, 1:00 PM", from: "Same Interview as"
        accept_confirm { click_button "Fold into one" }
      end

      expect(page).to have_text("Folded the two")
      expect(opportunity.interviews.reload).to contain_exactly(cancelled, screen)
      expect(Interview.exists?(copy.id)).to be(false)
    end
  end

  it "shows a closed Opportunity ending on its final Stage" do
    StageChanges.by_hand!(opportunity, "rejected", at: Time.zone.local(2026, 12, 2))

    visit opportunity_path(opportunity)

    expect(find(".stepper .step.end.rejected")).to have_text("Rejected").and have_text("2 Dec")
    expect(page).to have_css(".stepper .step.past", text: "Screening")
  end

  it "changes the Stage by hand from the hero" do
    visit opportunity_path(opportunity)
    select "Offer", from: "Stage"

    expect(page).to have_text("Northwind Freight moved to Offer.")
    expect(page).to have_current_path(opportunity_path(opportunity))
    expect(opportunity.reload.stage_changes.last).to have_attributes(from_stage: "screening", to_stage: "offer", cause: "by_hand")
  end

  it "saves the owner's Notes" do
    visit opportunity_path(opportunity)
    fill_in "Your notes", with: "Read the freight-routing blog posts"
    click_button "Save notes"

    expect(page).to have_text("Notes saved.")
    expect(page).to have_field("Your notes", with: "Read the freight-routing blog posts")
    expect(opportunity.reload.notes).to eq("Read the freight-routing blog posts")
  end

  it "names the Company of an Opportunity whose Company is unknown" do
    unknown = Opportunity.start!(stage: "screening", agency: Agency.create!(name: "Talentfront"))

    visit opportunity_path(unknown)
    within("#company-name") do
      find("button.val", text: "Company not known yet").click
      fill_in "Company name", with: "Quarry Labs"
      click_button "Save"
    end

    expect(page).to have_text("Company set to Quarry Labs.")
    within("#company-name") { expect(page).to have_text("Quarry Labs") }
    expect(unknown.reload.company.name).to eq("Quarry Labs")
  end

  it "renames a known Company" do
    visit opportunity_path(opportunity)
    within("#company-name") do
      find("button.val", text: "Northwind Freight").click
      fill_in "Company name", with: "Northwind Freight Co"
      click_button "Save"
    end

    expect(page).to have_text("Company renamed to Northwind Freight Co.")
    expect(northwind.reload.name).to eq("Northwind Freight Co")
  end

  it "opens from its card on Home" do
    opportunity

    visit root_path
    click_link "Northwind Freight"

    expect(page).to have_css(".hero h1", text: "Northwind Freight")
  end

  context "with Conversations" do
    include ActionView::RecordIdentifier

    def fixture(name)
      file_fixture("emails/#{name}.eml").read.gsub("\n", "\r\n")
    end

    let(:globex) { Opportunity.start!(stage: "applied", company: Company.create!(name: "Globex")) }
    let!(:ask) do
      Email.create!(email_attributes(subject: "Interview at Acme", thread_key: "<plain@acme.example>", from_name: "Jo Smith",
                                     raw_source: fixture("plain"), processing_state: :checked, relevant: true,
                                     sent_at: Time.utc(2026, 12, 1, 15)))
           .tap { OpportunityEmail.create!(opportunity:, email: _1) }
    end
    let!(:reply) do
      Email.create!(email_attributes(subject: "Re: Interview at Acme", thread_key: "<plain@acme.example>",
                                     raw_source: fixture("reply_quoted"), direction: :sent,
                                     from_address: "owner@home.example", sent_at: Time.utc(2026, 12, 1, 17)))
    end
    let!(:filtered) do
      Email.create!(email_attributes(subject: "Jobs you may like", thread_key: "<plain@acme.example>",
                                     processing_state: :filtered, prefilter_rule: "noise_list",
                                     sent_at: Time.utc(2026, 12, 1, 18)))
    end
    let!(:older) do
      Email.create!(email_attributes(subject: "Thanks for applying", thread_key: "<older@acme.example>",
                                     raw_source: fixture("html_only"), processing_state: :checked, relevant: true,
                                     sent_at: Time.utc(2026, 11, 20, 9)))
           .tap { OpportunityEmail.create!(opportunity:, email: _1) }
           .tap { OpportunityEmail.create!(opportunity: globex, email: _1) }
    end

    it "shows each Conversation in full, both sides, newest open and older ones folded" do
      visit opportunity_path(opportunity)

      within("details.conv[open]") do
        expect(page).to have_text("Interview at Acme").and have_text("3 messages")
        within("##{dom_id(reply)}") do
          expect(page).to have_text("You").and have_text("Thursday at 2pm works for me.")
          expect(page).to have_no_text("Could you do a call on Thursday")
          find("summary", text: "Show quoted text").click
          expect(page).to have_text("> Could you do a call on Thursday")
        end
        within("##{dom_id(filtered)}") do
          expect(page).to have_text("Filtered").and have_text("Kept from the LLM: Noise list")
          expect(page).to have_button("Check this email")
        end
      end

      folded = find("details.conv:not([open])", text: "Thanks for applying")
      expect(folded).to have_text("Dear Robert, Thank you for applying")
      folded.find("summary").click
      within(folded) do
        expect(page).to have_link("globex.example/roles/9", href: "https://globex.example/roles/9")
        expect(page).to have_text("Also on:").and have_link("Globex")
        expect(page).to have_no_css("img")
      end
    end

    it "jumps from a Timeline line to its message, opening its Conversation" do
      visit opportunity_path(opportunity)
      within(".tl") { click_link "Thanks for applying" }

      expect(page).to have_css("details.conv[open] ##{dom_id(older)}", text: "Dear Robert,")
    end

    it "tags a message that is only about another Opportunity" do
      theirs = Email.create!(email_attributes(subject: "Globex too?", thread_key: "<plain@acme.example>",
                                              processing_state: :checked, relevant: true, raw_source: fixture("plain"),
                                              sent_at: Time.utc(2026, 12, 1, 19)))
      OpportunityEmail.create!(opportunity: globex, email: theirs)
      visit opportunity_path(opportunity)

      expect(find("##{dom_id(theirs)}")).to have_css(".mtag", text: "about Globex")
      expect(find("##{dom_id(ask)}")).to have_no_css(".mtag")
      expect(find("##{dom_id(reply)}")).to have_no_css(".mtag")
    end
  end

  it "shows the Company profile, its brand colour and its logo, falling back to initials" do
    Setting.current.update!(brandfetch_client_id: "spec-client")
    northwind.add_domain("northwind.com")
    northwind.save!
    northwind.create_profile!(status: :found, looked_up_by: :domain, looked_up_at: Time.current,
                              summary: "Freight software for regional carriers.", headcount: "201-500",
                              total_funding: "$120M", last_round: "Series C, $60M", last_round_on: "March 2026",
                              website: "https://www.northwind.com", brand_colour: "#c2185b",
                              sources: [ "https://www.crunchbase.com/organization/northwind" ])

    visit opportunity_path(opportunity)

    within("#company-profile") do
      expect(page).to have_text("Freight software for regional carriers.")
      expect(page).to have_text("201-500 people")
      expect(page).to have_text("Series C, $60M, March 2026")
      expect(page).to have_link("crunchbase.com")
    end
    expect(find(".hero")[:style]).to include("#c2185b")
    # Brandfetch can't be reached from the specs, so the logo fails and the initials show.
    expect(page).to have_css(".hero .mono:not(.has-logo)", text: "NF")
    expect(page).to have_no_css(".mono img", visible: :all)
  end

  it "says why a Company has no profile and offers to look it up again" do
    northwind.create_profile!(status: :failed, failure_reason: "No LLM key is saved yet.")
    llm_setting # saved since

    visit opportunity_path(opportunity)

    within("#company-profile") do
      expect(page).to have_text("No profile yet. No LLM key is saved yet.")
      click_button "Look up again"
    end
    expect(page).to have_text("Looking up Northwind Freight.")
    expect(northwind.profile.reload).to be_looking_up
  end

  it "marks the Opportunity as not interested, which moves it to Withdrawn" do
    visit opportunity_path(opportunity)
    click_button "Not interested"

    expect(page).to have_text("Northwind Freight moved to Withdrawn.")
    expect(page).to have_no_button("Not interested")
    expect(opportunity.reload.stage).to eq("withdrawn")
    expect(opportunity.stage_changes.last).to have_attributes(to_stage: "withdrawn", cause: "by_hand")
  end
end
