require "rails_helper"

RSpec.describe "Removing an Opportunity that is not a job", type: :request do
  def checked_email(subject)
    Email.create!(email_attributes(subject:, processing_state: :checked, relevant: true, relevance_reason: "Looks like outreach"))
  end

  it "removes the Opportunity and keeps its Emails as Lookalikes" do
    email = checked_email("Verify your email address")
    opportunity = Opportunity.start!(stage: "prospect", cause: :email, email:)
    opportunity.opportunity_emails.create!(email:)

    post opportunity_removal_path(opportunity)

    expect(response).to redirect_to(root_path)
    expect(flash[:notice]).to eq("Removed Unknown company: not a job opportunity.")
    expect(Opportunity.exists?(opportunity.id)).to be(false)
    expect(email.reload).to have_attributes(relevant: false, relevance_reason: Opportunity::NOT_A_JOB)
    expect(email).to be_lookalike
  end

  it "leaves an Email alone while it still relates to another Opportunity" do
    email = checked_email("Two roles")
    removed = Opportunity.start!(stage: "prospect")
    kept = Opportunity.start!(stage: "applied")
    removed.opportunity_emails.create!(email:)
    kept.opportunity_emails.create!(email:)

    post opportunity_removal_path(removed)

    expect(email.reload.relevant).to be(true)
    expect(kept.reload.emails).to eq([ email ])
  end

  it "removes the Opportunities merged into it as well" do
    kept = Opportunity.start!(stage: "prospect")
    merged = Opportunity.start!(stage: "prospect")
    merged.update_columns(merged_into_id: kept.id)
    merged_again = Opportunity.start!(stage: "prospect")
    merged_again.update_columns(merged_into_id: merged.id)

    expect { post opportunity_removal_path(kept) }.to change(Opportunity, :count).by(-3)
  end

  it "offers the button on the Opportunity page" do
    opportunity = Opportunity.start!(stage: "prospect")

    get opportunity_path(opportunity)

    expect(response.body).to include(opportunity_removal_path(opportunity))
    expect(response.body).to include("Not a job")
  end
end
