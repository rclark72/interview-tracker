require "rails_helper"

# What's next on Home (release one spec, section 12): the week strip's Follow-ups and each card's
# next Interview, else next Follow-up, else waiting on the other side ("Waiting on them").
RSpec.describe "What's next on Home", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:today) { Date.new(2026, 12, 8) }

  def opportunity(stage, name)
    Opportunity.start!(stage:, company: Company.create!(name:), role_title: "#{name} role")
  end

  def page = Nokogiri::HTML(response.body)

  def card(name) = page.at_css(".card:contains('#{name} role')")

  it "puts Follow-ups in the week strip and shows each card's next step" do
    travel_to(today.in_time_zone.change(hour: 9)) do
      late = opportunity("applied", "Quarry Labs")
      late.follow_ups.add_by_hand!(what: "Send the references", due_on: today - 1)
      soon = opportunity("screening", "Northwind Freight")
      soon.follow_ups.add_by_hand!(what: "Book the call", due_on: today + 2)
      interviewing = opportunity("interviewing", "Orbit Works")
      interviewing.follow_ups.add_by_hand!(what: "Read the paper", due_on: today + 1)
      Interview.create!(opportunity: interviewing, kind: :technical, status: :scheduled,
                        starts_at: Time.zone.local(2026, 12, 11, 14))
      waiting = Opportunity.start!(stage: "offer", company: Company.create!(name: "Glasshouse"),
                                   role_title: "Glasshouse role", at: Time.zone.local(2026, 11, 20, 9))
      waiting.emails << Email.create!(email_attributes(sent_at: Time.zone.local(2026, 12, 5, 9)))
      waiting.follow_ups.add_by_hand!(what: "Say thanks", due_on: today - 3).done!
      opportunity("prospect", "Lumen")

      get root_path

      overdue = page.at_css(".week .latecol .wk-i.late")
      expect(overdue.text.squish).to eq("Quarry Labs Send the references")
      expect(page.at_css(".week .wk-d:contains('Thu 10') .wk-i.you").text.squish).to eq("Northwind Freight Book the call")

      expect(card("Quarry Labs").at_css(".nl.you.late").text).to eq("You: Send the references · overdue")
      expect(card("Northwind Freight").at_css(".nl.you:not(.late)").text).to eq("You: Book the call · Thu 10 Dec")
      expect(card("Orbit Works").at_css(".nl.int").text).to start_with("Technical · Fri 11 Dec")
      expect(card("Glasshouse").at_css(".nl.them").text).to eq("Waiting on them · quiet since 5 Dec, Ghosted on 15 Dec")
      expect(card("Lumen").at_css(".nl")).to be_nil
    end
  end
end
