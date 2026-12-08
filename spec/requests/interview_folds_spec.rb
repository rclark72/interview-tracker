require "rails_helper"

RSpec.describe "Same as… on an Interview card", type: :request do
  let(:opportunity) { Opportunity.start!(stage: "screening", company: Company.create!(name: "Pinecrest Rentals")) }
  let(:tuesday) { Time.utc(2026, 12, 8, 18) }
  let(:friday) { Time.utc(2026, 12, 4, 18) }

  it "folds the Interview into the one picked, which keeps its time and gains the other's as an earlier one" do
    keeper = opportunity.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: tuesday)
    copy = opportunity.interviews.create!(kind: :other, status: :done, starts_at: friday)

    post interview_fold_path(copy), params: { into_id: keeper.id }

    expect(response).to redirect_to(opportunity_path(opportunity, anchor: "interviews-heading"))
    expect(opportunity.interviews.reload).to eq([ keeper ])
    expect(keeper.reload).to have_attributes(starts_at: tuesday, earlier_times: [ friday ])
  end

  it "always keeps the one with a calendar invite" do
    invite = opportunity.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: tuesday, calendar_uid: "a")
    copy = opportunity.interviews.create!(kind: :other, status: :proposed)

    post interview_fold_path(invite), params: { into_id: copy.id }

    expect(opportunity.interviews.reload).to eq([ invite ])
  end

  it "won't fold into an Interview of another Opportunity" do
    copy = opportunity.interviews.create!(kind: :other, status: :proposed)
    elsewhere = Opportunity.start!(stage: "screening").interviews.create!(kind: :other, status: :proposed)

    post interview_fold_path(copy), params: { into_id: elsewhere.id }

    expect(response).to have_http_status(:not_found)
    expect(Interview.count).to eq(2)
  end
end
