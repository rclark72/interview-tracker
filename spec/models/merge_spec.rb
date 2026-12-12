require "rails_helper"

# Every Merge is recorded and can be undone, whoever made it (docs/adr/0004-every-merge-automatic-and-undoable.md).
RSpec.describe Merge do
  include ActiveJob::TestHelper

  let(:quarry) { Company.create!(name: "Quarry Labs") }

  describe "a hand merge of two Opportunities" do
    let(:first_email) { Email.create!(email_attributes(subject: "Thanks for applying")) }
    let(:second_email) { Email.create!(email_attributes(subject: "Recruiter outreach")) }
    let(:jo) { Contact.create!(name: "Jo Park") }
    let!(:kept) do
      Opportunity.start!(stage: "screening", company: quarry, role_title: "Staff Engineer").tap do |opportunity|
        OpportunityEmail.create!(opportunity:, email: first_email)
      end
    end
    let!(:other) do
      Opportunity.start!(stage: "applied", company: quarry, role_title: "Staff Engineer", role_compensation: "€120k").tap do |opportunity|
        OpportunityEmail.create!(opportunity:, email: second_email)
        opportunity.participants.create!(contact: jo, part: :recruiter)
      end
    end

    it "is recorded as a hand merge, and undoing it gives the merged-away one back what it had" do
      HandMerge.new(kept, other).merge!

      merge = Merge.sole
      expect(merge).to have_attributes(kept:, other:, automatic: false, state: "merged")

      merge.undo!

      expect(other.reload.merged_into).to be_nil
      expect(other.emails).to contain_exactly(second_email)
      expect(other.participants.map(&:contact)).to eq([ jo ])
      expect(kept.reload.emails).to contain_exactly(first_email)
      expect(kept.role_compensation).to be_nil
      expect(merge.reload).to be_undone
    end

    it "leaves mail that arrived since on the kept one" do
      HandMerge.new(kept, other).merge!
      later = Email.create!(email_attributes(subject: "Next steps"))
      OpportunityEmail.create!(opportunity: kept, email: later)

      Merge.sole.undo!

      expect(kept.reload.emails).to contain_exactly(first_email, later)
      expect(other.reload.emails).to contain_exactly(second_email)
    end

    it "marks the pair not the same, so it is never merged automatically again" do
      HandMerge.new(kept, other).merge!
      Merge.sole.undo!

      expect(MergeSuggestion.sole).to have_attributes(records: [ kept, other ], state: "not_same")
      expect(AutomaticMerge.merge_if_sure!(kept.reload, other.reload, revealed: false)).to be_nil
    end

    it "removes the Suggested changes it made when it is undone, used or not, and leaves those from Emails" do
      other.update!(role_title: "Staff Software Engineer", role_location: "Berlin")
      kept.update!(role_location: "Remote")
      from_email = other.suggested_changes.create!(field_name: "role_level", proposed_value: "Staff", email: second_email)
      merge = HandMerge.new(kept, other).merge!
      expect(merge.suggested_changes.map(&:field_name)).to contain_exactly("role_title", "role_location")
      merge.suggested_changes.find_by!(field_name: "role_location").keep!

      merge.undo!

      expect(SuggestedChange.all).to eq([ from_email ])
      expect(from_email.reload.record).to eq(other)
    end

    it "puts back what the kept one had where the owner used a Suggested change it made" do
      other.update!(role_title: "Staff Software Engineer", role_location: "Berlin")
      kept.update!(role_location: "Remote")
      merge = HandMerge.new(kept, other).merge!
      merge.suggested_changes.find_by!(field_name: "role_title").use!
      merge.suggested_changes.find_by!(field_name: "role_location").use!
      kept.reload.update!(role_location: "Lisbon")

      merge.undo!

      expect(kept.reload).to have_attributes(role_title: "Staff Engineer", role_location: "Lisbon")
      expect(other.reload).to have_attributes(role_title: "Staff Software Engineer", role_location: "Berlin")
      expect(SuggestedChange.count).to eq(0)
    end

    it "is refused a second time" do
      HandMerge.new(kept, other).merge!
      Merge.sole.undo!

      expect { Merge.sole.undo! }.to raise_error(Flag::CannotUndo, /already undone/)
    end
  end

  describe "a hand merge of two Companies" do
    let!(:kept) { Company.create!(name: "Northwind").tap { _1.add_domain("northwind.example") && _1.save! } }
    let!(:other) { Company.create!(name: "Northwind Freight").tap { _1.add_domain("northwindfreight.example") && _1.save! } }
    let!(:mine) { Opportunity.start!(company: kept, role_title: "Staff Engineer") }
    let!(:theirs) { Opportunity.start!(company: other, role_title: "Platform Lead") }
    let!(:jo) { Contact.create!(name: "Jo Park", employer: other) }

    it "keeps the merged-away Company, and undoing it gives that Company back what it had" do
      HandMerge.new(kept, other).merge!
      expect(other.reload.merged_into).to eq(kept)
      expect(kept.reload.name).to eq("Northwind")
      later = Opportunity.start!(company: kept.reload, role_title: "Data Engineer")

      Merge.sole.undo!

      expect(other.reload).to have_attributes(merged_into: nil, name: "Northwind Freight")
      expect(kept.reload.name).to eq("Northwind")
      expect(other.opportunities).to contain_exactly(theirs)
      expect(kept.opportunities).to contain_exactly(mine, later)
      expect(other.domain_names).to eq([ "northwindfreight.example" ])
      expect(Company.for_domain("northwindfreight.example")).to eq(other)
      expect(jo.reload.employer).to eq(other)
    end

    it "leaves what arrived since on the kept one" do
      HandMerge.new(kept, other).merge!
      kept.reload.add_domain("northwind.io")
      kept.save!
      later = Opportunity.start!(company: kept, role_title: "Data Engineer")
      OpportunityEmail.create!(opportunity: later, email: Email.create!(email_attributes(from_address: "talent@northwind.io")))

      Merge.sole.undo!

      expect(kept.reload.domain_names).to contain_exactly("northwind.example", "northwind.io")
      expect(kept.opportunities).to contain_exactly(mine, later)
      expect(other.reload.domain_names).to eq([ "northwindfreight.example" ])
      expect(other.opportunities).to contain_exactly(theirs)
    end

    it "marks the pair not the same" do
      HandMerge.new(kept, other).merge!
      Merge.sole.undo!

      expect(described_class.not_same?(kept, other)).to be(true)
      expect(described_class.not_same?(other, kept)).to be(true)
    end

    it "is never found by name once merged away" do
      HandMerge.new(kept, other).merge!

      expect(Company.named("Northwind Freight")).to be_nil
    end

    it "answers the pair's Merge suggestion, carries the other's over, and gives them back on Undo" do
      pair = MergeSuggestion.of_pair(kept, other).sole
      third = Company.create!(name: "Freightways")
      carried = MergeSuggestion.suggest!(other, third, reason: :close_names)

      HandMerge.new(kept, other).merge!

      expect(pair.reload).to be_merged
      expect(carried.reload.records).to eq([ kept, third ])

      Merge.sole.undo!

      expect(pair.reload).to be_not_same
      expect(carried.reload.records).to eq([ other, third ])
      expect(carried).to be_open
    end
  end

  describe "a hand merge of two Contacts" do
    let(:quarry_opportunity) { Opportunity.start!(stage: "screening", company: quarry) }
    let!(:kept) { Contact.create!(name: "Jo Park", employer: quarry).tap { _1.add_address("jo@quarry.example") && _1.save! } }
    let!(:other) { Contact.create!(name: "Joanna Park").tap { _1.add_address("joanna@gmail.example") && _1.save! } }

    it "keeps the merged-away Contact, and undoing it gives them back their addresses, parts and Interviews" do
      quarry_opportunity.participants.create!(contact: kept, part: :recruiter)
      quarry_opportunity.participants.create!(contact: other, part: :recruiter)
      quarry_opportunity.participants.create!(contact: other, part: :interviewer)
      screen = quarry_opportunity.interviews.create!(kind: :phone_screen, status: :proposed)
      screen.contacts << kept << other

      HandMerge.new(kept, other).merge!
      expect(other.reload.merged_into).to eq(kept)
      kept.reload.add_address("jo.park@quarry.example")
      kept.save!

      Merge.sole.undo!

      expect(other.reload).to have_attributes(merged_into: nil, name: "Joanna Park")
      expect(kept.reload.name).to eq("Jo Park")
      expect(other.addresses.map(&:address)).to eq([ "joanna@gmail.example" ])
      expect(kept.addresses.map(&:address)).to contain_exactly("jo@quarry.example", "jo.park@quarry.example")
      expect(other.participants.map(&:part)).to contain_exactly("recruiter", "interviewer")
      expect(kept.participants.map(&:part)).to contain_exactly("recruiter")
      expect(screen.reload.contacts).to contain_exactly(kept, other)
      expect(Contact.for_address("joanna@gmail.example")).to eq(other)
    end

    it "gives the other Contact back their Contact profile when the merge gave it to the kept one" do
      profile = other.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                                     raw: apify_record("a-full-profile"), web_findings_status: :found)

      HandMerge.new(kept, other).merge!
      expect(profile.reload.contact).to eq(kept)
      Merge.sole.undo!

      expect(profile.reload.contact).to eq(other)
      expect(kept.reload.profile).to be_nil
    end

    it "merges and gives back a Contact known only by address, read afresh" do
      address_only = Contact.new.tap { _1.add_address("jo.park@gmail.example") }.tap(&:save!)

      HandMerge.new(Contact.find(kept.id), Contact.find(address_only.id)).merge!

      expect(address_only.reload.merged_into).to eq(kept)
      Merge.sole.undo!
      expect(address_only.reload).to have_attributes(merged_into: nil, addresses: [ have_attributes(address: "jo.park@gmail.example") ])
    end

    it "writes each Interviewer brief once when it is undone, a failed one included" do
      apify_setting
      llm_setting
      screen = quarry_opportunity.interviews.create!(kind: :technical, status: :proposed, contacts: [ kept, other ])
      other.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found,
                            raw: apify_record("a-full-profile"), web_findings_status: :found)
      HandMerge.new(kept, other).merge!
      InterviewerBrief.sole.update!(status: :failed)
      clear_enqueued_jobs

      Merge.sole.undo!

      expect(WriteInterviewerBriefJob).to have_been_enqueued.once.with(InterviewerBrief.find_by!(interview: screen, contact_profile: other.reload.profile))
    end

    it "is never found by name once merged away" do
      HandMerge.new(kept, other).merge!

      expect(Contact.unmerged.where(name: "Joanna Park")).to be_empty
      expect(Contact.for_address("joanna@gmail.example")).to eq(kept)
    end
  end

  describe "a hand merge of two Companies" do
    it "merges the Opportunities it leaves surely the same, each with a Flag, and undoing it undoes them" do
      quarry_opportunity = Opportunity.start!(stage: "screening", company: quarry, role_title: "Staff Engineer")
      other = Company.create!(name: "QL Robotics")
      other_opportunity = Opportunity.start!(stage: "applied", company: other, role_title: "Staff Engineer")

      merge = HandMerge.new(quarry, other).merge!

      expect(other_opportunity.reload.merged_into).to eq(quarry_opportunity)
      expect(Merge.find_by(other: other_opportunity)).to have_attributes(caused_by: merge, automatic: true)
      expect(Flag.open.merged.map(&:record)).to eq([ Merge.find_by(other: other_opportunity) ])

      merge.undo!

      expect(other_opportunity.reload).to have_attributes(merged_into: nil, company: other)
      expect(Flag.open).to be_empty
    end
  end

  describe "renaming a Company or an Agency to another's name" do
    it "merges the renamed Company into the one already called that, with a Flag, and undoing the Flag splits them" do
      quarry_opportunity = Opportunity.start!(company: quarry, role_title: "Staff Engineer")
      renamed = Company.create!(name: "Quarry")
      renamed_opportunity = Opportunity.start!(company: renamed, role_title: "Platform Lead")

      merge = renamed.rename_by_hand!("QUARRY LABS Ltd")

      expect(merge).to have_attributes(kept: quarry, other: renamed, automatic: true)
      expect(renamed.reload.merged_into).to eq(quarry)
      expect(quarry.reload.name).to eq("Quarry Labs")
      expect(quarry.opportunities).to contain_exactly(quarry_opportunity, renamed_opportunity)
      expect(merge.suggested_changes.sole).to have_attributes(record: quarry, field_name: "name", proposed: "QUARRY LABS Ltd")
      expect(Flag.sole).to have_attributes(record: merge, change_kind: "merged", reason: "renamed_to_taken_name", state: "open")

      Flag.sole.undo!

      expect(renamed.reload).to have_attributes(merged_into: nil, name: "Quarry")
      expect(renamed.opportunities).to contain_exactly(renamed_opportunity)
      expect(merge.reload).to be_undone
    end

    it "merges the Opportunities the Company merge leaves surely the same, and undoing the rename's Flag splits them too" do
      quarry_opportunity = Opportunity.start!(stage: "screening", company: quarry, role_title: "Staff Engineer")
      renamed = Company.create!(name: "Quarry")
      renamed_opportunity = Opportunity.start!(stage: "applied", company: renamed, role_title: "Staff Engineer")

      merge = renamed.rename_by_hand!("Quarry Labs")

      expect(renamed_opportunity.reload.merged_into).to eq(quarry_opportunity)
      expect(Merge.find_by(other: renamed_opportunity)).to have_attributes(caused_by: merge, automatic: true)
      expect(Flag.open.merged.count).to eq(2)

      Flag.find_by(record: merge).undo!

      expect(renamed_opportunity.reload).to have_attributes(merged_into: nil, company: renamed)
    end

    it "merges the renamed Agency into the one already called that, with a Flag, and undoing the Merge answers the Flag" do
      talentfront = Agency.create!(name: "Talentfront")
      renamed = Agency.create!(name: "Talent Front")
      opportunity = Opportunity.start!(agency: renamed, role_title: "Platform Lead")

      merge = renamed.rename_by_hand!("talentfront, inc.")

      expect(merge).to have_attributes(kept: talentfront, other: renamed, automatic: true)
      expect(opportunity.reload.agency).to eq(talentfront)
      expect(Flag.sole).to have_attributes(record: merge, reason: "renamed_to_taken_name")
      expect(merge.suggested_changes.sole).to have_attributes(record: talentfront, field_name: "name", proposed: "talentfront, inc.")

      merge.undo!

      expect(renamed.reload).to have_attributes(merged_into: nil, name: "Talent Front")
      expect(opportunity.reload.agency).to eq(renamed)
      expect(Flag.sole).to be_undone
    end

    it "leaves no Suggested change when the owner typed the name exactly as the one already called that has it" do
      Agency.create!(name: "Talentfront")
      renamed = Agency.create!(name: "Talent Front")

      merge = renamed.rename_by_hand!("  Talentfront ")

      expect(merge).to have_attributes(automatic: true)
      expect(SuggestedChange.count).to eq(0)
    end

    it "renames as usual to a name no other has, or to its own with another legal suffix" do
      talentfront = Agency.create!(name: "Talentfront")

      expect(talentfront.rename_by_hand!("Talentfront, LLC")).to be_nil
      expect(talentfront.reload.name).to eq("Talentfront, LLC")
      expect(quarry.rename_by_hand!("Quarry Robotics")).to be_nil
      expect(quarry.reload.name).to eq("Quarry Robotics")
      expect(Merge.count).to eq(0)
    end
  end

  describe "an Automatic merge" do
    let!(:kept) { Opportunity.start!(stage: "screening", company: quarry, role_title: "Staff Engineer") }
    let!(:other) { Opportunity.start!(stage: "applied", company: quarry, role_title: "Staff Engineer") }

    before { AutomaticMerge.merge_if_sure!(kept, other, revealed: false) }

    it "is recorded as automatic, with its Flag" do
      expect(Merge.sole).to have_attributes(kept:, other:, automatic: true)
      expect(Flag.sole).to have_attributes(record: Merge.sole, state: "open")
    end

    it "answers its Flag when it is undone from the history" do
      Merge.sole.undo!

      expect(other.reload.merged_into).to be_nil
      expect(Flag.sole).to be_undone
    end

    it "is undone when its Flag is" do
      Flag.sole.undo!

      expect(other.reload.merged_into).to be_nil
      expect(Merge.sole).to be_undone
    end
  end
end
