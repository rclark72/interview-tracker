require "rails_helper"

RSpec.describe "Links in a message on the Opportunity page", type: :request do
  let(:opportunity) { Opportunity.start!(stage: "screening", company: Company.create!(name: "Northwind Freight")) }

  it "shows each web address short and links it to the whole address" do
    source = <<~MAIL.gsub("\n", "\r\n")
      From: Jo Smith <jo@northwind.example>
      To: owner@home.example
      Subject: Next steps
      Message-ID: <links@northwind.example>
      Content-Type: text/plain; charset=UTF-8

      Pick a time at https://calendly.com/jo-smith/30min?month=2026-12.
      The posting (https://www.northwind.example/careers/staff-engineer) has the details.
      <script>alert(1)</script>
    MAIL
    email = Email.create!(email_attributes(subject: "Next steps", raw_source: source, processing_state: :checked,
                                           relevant: true))
    OpportunityEmail.create!(opportunity:, email:)

    get opportunity_path(opportunity)

    page = Nokogiri::HTML(response.body)
    links = page.css("##{ActionView::RecordIdentifier.dom_id(email)} .mtext.short a")
    expect(links.map { [ _1.text, _1["href"] ] }).to eq([
      [ "calendly.com/jo-smith/30min…", "https://calendly.com/jo-smith/30min?month=2026-12" ],
      [ "northwind.example/careers/staff-engineer", "https://www.northwind.example/careers/staff-engineer" ]
    ])
    expect(links.map { _1["target"] }.uniq).to eq([ "_blank" ])
    expect(page.at_css(".mtext.short").text).to include("30min….\nThe posting (northwind.example/careers/staff-engineer) has")
    expect(page.at_css(".mtext.short").text).to include("<script>alert(1)</script>")
    expect(page.css(".mtext script")).to be_empty
  end
end
