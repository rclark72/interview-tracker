require "rails_helper"
require Rails.root.join("db/migrate/20261212013440_merge_sure_duplicates_once")

# When every Merge became automatic when sure and undoable, a one-time pass checked the
# Companies, Agencies and Contacts already in the tracker, and the open Merge suggestions, against
# the new rules, and merged the sure ones, each with a Flag
# (docs/adr/0004-every-merge-automatic-and-undoable.md).
RSpec.describe MergeSureDuplicatesOnce do
  include ActiveJob::TestHelper

  def migrate
    ActiveRecord::Migration.suppress_messages { described_class.new.migrate(:up) }
  end

  def merge_flags = Flag.open.where(change_kind: :merged, reason: :automatic_merge)

  it "merges Companies, and Agencies, made with the same name before legal suffixes were set aside, into the oldest" do
    acme = Company.create!(name: "Acme")
    acme_inc = Company.create!(name: "Acme, Inc.")
    hays = Agency.create!(name: "Hays")
    hays_ltd = Agency.create!(name: "HAYS Ltd")

    migrate

    expect(acme_inc.reload.merged_into).to eq(acme)
    expect(hays_ltd.reload.merged_into).to eq(hays)
    expect(Merge.all).to contain_exactly(have_attributes(kept: acme, other: acme_inc, automatic: true),
                                         have_attributes(kept: hays, other: hays_ltd, automatic: true))
    expect(merge_flags.map(&:record)).to match_array(Merge.all)
  end

  it "merges Companies whose Company profiles show they are the same one, and the Opportunities that leaves surely the same" do
    northwind = Company.create!(name: "Northwind").tap { _1.add_domain("northwind.com") && _1.save! }
    freight = Company.create!(name: "Northwind Freight")
    CompanyProfile.of(freight).update!(status: :found, looked_up_by: :website, website: "https://www.northwind.com")
    applied = Opportunity.start!(stage: "applied", company: northwind, role_title: "Platform Engineer")
    outreach = Opportunity.start!(stage: "prospect", company: freight, role_title: "Platform Engineer")

    migrate

    company_merge = Merge.find_by!(kept: northwind, other: freight)
    expect(outreach.reload.merged_into).to eq(applied)
    expect(Merge.find_by!(kept: applied, other: outreach).caused_by).to eq(company_merge)
    expect(merge_flags.count).to eq(2)
  end

  it "merges Contacts with the same full name at one Company, but never two with different confirmed Contact profiles" do
    acme = Company.create!(name: "Acme")
    jo = contact_made_before("Jo Park", acme, "jo@acme.example")
    second = contact_made_before("Jo Park", acme, "jpark@acme.example")
    contact_made_before("Sam Lee", acme, "sam@acme.example", profile: "sam-lee")
    other_sam = contact_made_before("Sam Lee", acme, "slee@acme.example", profile: "sam-lee-2")

    migrate

    expect(second.reload.merged_into).to eq(jo)
    expect(Merge.sole).to have_attributes(kept: jo, other: second, automatic: true)
    expect(merge_flags.sole.record).to eq(Merge.sole)
    expect(other_sam.reload.merged_into).to be_nil
  end

  it "merges the Opportunities of an open Merge suggestion that pass the rules, and answers it" do
    acme = Company.create!(name: "Acme")
    applied = Opportunity.start!(stage: "applied", company: acme, role_title: "Sr. Backend Developer")
    outreach = Opportunity.start!(stage: "prospect", company: acme, role_title: "Senior Backend Developer")
    similar = Opportunity.start!(stage: "prospect", company: acme, role_title: "Staff Backend Developer, Payments")
    sure = MergeSuggestion.create!(record: applied, other_record: outreach, reason: MergeSuggestion::REASONS[:similar_role])
    unsure = MergeSuggestion.create!(record: applied, other_record: similar, reason: MergeSuggestion::REASONS[:similar_role])

    migrate

    expect(outreach.reload.merged_into).to eq(applied)
    expect(sure.reload).to be_merged
    expect(unsure.reload).to be_open
    expect(merge_flags.sole.record).to eq(Merge.sole)
  end

  it "leaves apart a pair the owner called not the same" do
    acme = Company.create!(name: "Acme")
    acme_inc = Company.create!(name: "Acme Inc")
    MergeSuggestion.create!(record: acme, other_record: acme_inc, reason: MergeSuggestion::REASONS[:close_names], state: :not_same)

    migrate

    expect(acme_inc.reload.merged_into).to be_nil
    expect(Merge.count).to eq(0)
  end

  it "keeps hand merges made before every Merge was recorded as they were, with nothing to undo them by" do
    acme = Company.create!(name: "Acme")
    kept = Opportunity.start!(stage: "applied", company: acme, role_title: "Platform Engineer")
    merged_away = Opportunity.start!(stage: "prospect", company: acme, role_title: "Platform Engineer")
    merged_away.update!(merged_into: kept)
    gone = Company.create!(name: "Acme Ltd").tap { _1.update!(merged_into: acme) }

    migrate

    expect(merged_away.reload.merged_into).to eq(kept)
    expect(gone.reload.merged_into).to eq(acme)
    expect(Merge.count).to eq(0)
    expect(Flag.count).to eq(0)
  end

  # Made before Contacts with the same full name at one Company merged on their own: they are put
  # at the Company without the save that would run that rule now.
  def contact_made_before(name, employer, address, profile: nil)
    contact = Contact.new(name:).tap { _1.add_address(address) }.tap(&:save!)
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/#{profile}", slug: profile, status: :found) if profile
    contact.tap { _1.update_columns(employer_type: "Company", employer_id: employer.id) }
  end
end
