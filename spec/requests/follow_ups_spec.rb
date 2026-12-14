require "rails_helper"

RSpec.describe "What's next on the Opportunity page", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:opportunity) { Opportunity.start!(stage: "screening", company: Company.create!(name: "Northwind Freight")) }

  it "lists the open Follow-ups soonest due first, with where each came from and when it is due" do
    # Times are made in the zone the page shows them in.
    zone = ActiveSupport::TimeZone[Setting.current.display_time_zone]
    travel_to zone.local(2026, 12, 8, 9) do
      ask = Email.create!(email_attributes(subject: "Times for a call?"))
      opportunity.emails << ask
      interview = Interview.create!(opportunity:, kind: :technical, status: :scheduled,
                                    starts_at: zone.local(2026, 12, 10, 14))
      opportunity.follow_ups.add_by_hand!(what: "Read the engineering blog", due_on: nil)
      opportunity.follow_ups.create!(kind: :prep, source: :interview, interview:, what: "Prepare for the technical",
                                     due_on: Date.new(2026, 12, 9))
      opportunity.follow_ups.create!(kind: :reply_owed, source: :email, email: ask, what: "Send times for a call",
                                     due_on: Date.new(2026, 12, 7))
      opportunity.follow_ups.create!(kind: :thank_you, source: :interview, interview:, what: "Thank the panel")
      opportunity.follow_ups.add_by_hand!(what: "Sent already", due_on: nil).done!
      opportunity.follow_ups.create!(kind: :thank_you, source: :interview, interview:, what: "Thank Priya").done!

      get opportunity_path(opportunity)

      items = Nokogiri::HTML(response.body).css(".nx-item")
      expect(items.map { _1.at_css(".grow").text.squish }).to eq([
        "Reply owed: Send times for a call from Times for a call? · due Mon 7 Dec",
        "Prep: Prepare for the technical for Technical · scheduled · Thu 10 Dec, 2:00 PM · due Wed 9 Dec",
        "Own: Read the engineering blog added by you",
        "Thank-you: Thank the panel for Technical · scheduled · Thu 10 Dec, 2:00 PM"
      ])
      expect(items.first.at_css(".overdue").text).to eq("due Mon 7 Dec")
      expect(items[1].at_css(".overdue")).to be_nil
      expect(items.first.at_css("a")["href"]).to eq("#email_#{ask.id}")
      expect(items.first.css("button").map(&:text)).to eq([ "Done", "Not needed" ])
      expect(response.body).to include("Add a follow-up")
      timeline = Nokogiri::HTML(response.body).css(".tl li").map { _1.text.squish }
      expect(timeline).to include(a_string_including("Thank-you: Thank Priya done Reopen"))
    end
  end

  it "names the kind of source of a Follow-up whose Email or Interview is gone" do
    ask = Email.create!(email_attributes(subject: "Times for a call?"))
    interview = Interview.create!(opportunity:, kind: :technical, status: :scheduled, starts_at: 2.days.from_now)
    opportunity.follow_ups.create!(kind: :reply_owed, source: :email, email: ask, what: "Send times for a call")
    opportunity.follow_ups.create!(kind: :prep, source: :interview, interview:, what: "Prepare for the technical")
    ask.destroy!
    interview.destroy!

    get opportunity_path(opportunity)

    expect(Nokogiri::HTML(response.body).css(".nx-item .grow").map { _1.text.squish }).to eq([
      "Reply owed: Send times for a call from an Email",
      "Prep: Prepare for the technical for an Interview"
    ])
  end

  it "offers no Add a follow-up or Reopen at a final Stage, and refuses both" do
    rejected = Opportunity.start!(stage: "rejected", company: Company.create!(name: "Quarry Labs"))
    closed = rejected.follow_ups.add_by_hand!(what: "Send portfolio", due_on: nil).tap(&:not_needed!)

    get opportunity_path(rejected)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css(".tl li:contains('Send portfolio')")).to be_present
    expect(page.css("form[action='#{opportunity_follow_ups_path(rejected)}']")).to be_empty
    expect(page.css("form[action='#{opportunity_follow_up_path(rejected, closed)}']")).to be_empty

    post opportunity_follow_ups_path(rejected), params: { what: "Send references", due_on: "" }
    expect(response).to redirect_to(opportunity_path(rejected))
    expect(flash[:alert]).to be_present

    patch opportunity_follow_up_path(rejected, closed), params: { state: "open" }
    expect(response).to redirect_to(opportunity_path(rejected))
    expect(flash[:alert]).to be_present
    expect(rejected.follow_ups.reload.map(&:state)).to eq([ "not_needed" ])
  end

  it "adds an Own Follow-up by hand" do
    post opportunity_follow_ups_path(opportunity), params: { what: "Send portfolio", due_on: "2026-12-10" }

    expect(response).to redirect_to(opportunity_path(opportunity))
    expect(opportunity.follow_ups.sole).to have_attributes(kind: "own", source: "by_hand", state: "open",
                                                           what: "Send portfolio", due_on: Date.new(2026, 12, 10))
  end

  it "adds nothing without saying what the Follow-up is" do
    post opportunity_follow_ups_path(opportunity), params: { what: " ", due_on: "" }

    expect(response).to redirect_to(opportunity_path(opportunity))
    expect(flash[:alert]).to be_present
    expect(opportunity.follow_ups).to be_empty
  end

  it "closes a Follow-up by hand as Done or Not needed" do
    first = opportunity.follow_ups.add_by_hand!(what: "Send portfolio", due_on: nil)
    second = opportunity.follow_ups.add_by_hand!(what: "Send references", due_on: nil)

    patch opportunity_follow_up_path(opportunity, first), params: { state: "done" }
    patch opportunity_follow_up_path(opportunity, second), params: { state: "not_needed" }

    expect(response).to redirect_to(opportunity_path(opportunity))
    expect(first.reload).to have_attributes(state: "done", closed_reason: "by_hand")
    expect(second.reload).to have_attributes(state: "not_needed", closed_reason: "by_hand")
  end

  it "reopens a Follow-up that closed by itself" do
    ask = Email.create!(email_attributes(subject: "Times for a call?"))
    reply = Email.create!(email_attributes(subject: "Re: Times for a call?", direction: :sent, from_address: spec_inbox.address))
    follow_up = opportunity.follow_ups.create!(kind: :reply_owed, source: :email, email: ask, what: "Send times")
    follow_up.close!(:done, reason: :reply_sent, email: reply)

    patch opportunity_follow_up_path(opportunity, follow_up), params: { state: "open" }

    expect(follow_up.reload).to have_attributes(state: "open", closed_reason: nil, closed_by_email: nil)
    expect(follow_up.reopened_at).to be_present
  end

  it "refuses a state a Follow-up can't have, and one from another Opportunity" do
    follow_up = opportunity.follow_ups.add_by_hand!(what: "Send portfolio", due_on: nil)
    other = Opportunity.start!(stage: "applied")

    patch opportunity_follow_up_path(opportunity, follow_up), params: { state: "snoozed" }
    expect(response).to have_http_status(:bad_request)

    patch opportunity_follow_up_path(other, follow_up), params: { state: "done" }
    expect(response).to have_http_status(:not_found)
    expect(follow_up.reload).to be_open
  end
end
