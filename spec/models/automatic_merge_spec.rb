require "rails_helper"

RSpec.describe AutomaticMerge do
  let(:northwind) { Company.create!(name: "Northwind Freight") }
  let(:harbor) { Agency.create!(name: "Harborline Talent") }

  def contact(name)
    Contact.create!(name:)
  end

  def opportunity(stage: "applied", company: northwind, title: "Senior Software Engineer", **attributes)
    Opportunity.start!(stage:, company:, role_title: title, **attributes)
  end

  describe ".sure?" do
    it "is sure of two at one Company with the same Role title and no Agency" do
      expect(described_class.sure?(opportunity, opportunity(title: "Sr. SWE"), revealed: false)).to be(true)
    end

    it "is not sure of titles that are only similar" do
      expect(described_class.sure?(opportunity, opportunity(title: "Software Engineer"), revealed: false)).to be(false)
    end

    it "is sure whatever the Agencies, as the Company's own mail rarely names the recruiter" do
      expect(described_class.sure?(opportunity, opportunity(agency: harbor), revealed: false)).to be(true)
    end

    it "is not sure across Companies, or of one that has closed or been merged away" do
      elsewhere = Company.create!(name: "Elsewhere")
      expect(described_class.sure?(opportunity, opportunity(company: elsewhere), revealed: false)).to be(false)
      expect(described_class.sure?(opportunity, opportunity(stage: "rejected"), revealed: false)).to be(false)
      first = opportunity
      expect(described_class.sure?(first, opportunity(merged_into: opportunity), revealed: false)).to be(false)
    end

    it "is never sure of a pair the owner called not the same" do
      first = opportunity
      second = opportunity
      MergeSuggestion.suggest!(first, second, reason: :similar_role).not_the_same!

      expect(described_class.sure?(first, second, revealed: false)).to be(false)
    end

    it "is sure even when both sides locked a field with different values" do
      first = opportunity
      second = opportunity
      first.edit_by_hand!("role_location", "Berlin")
      second.edit_by_hand!("role_location", "Hamburg")

      expect(described_class.sure?(first, second, revealed: false)).to be(true)
    end

    describe "for a revealed Company" do
      it "is sure when the Company has no other live Opportunity and a title is similar or blank" do
        revealed = opportunity(stage: "screening", agency: harbor, title: "Software Engineer")
        existing = opportunity

        expect(described_class.sure?(revealed, existing, revealed: true)).to be(true)
        revealed.update!(role_title: nil)
        expect(described_class.sure?(revealed, existing, revealed: true)).to be(true)
      end

      it "is not sure when the Company has another live Opportunity" do
        revealed = opportunity(agency: harbor, title: nil)
        existing = opportunity
        opportunity(title: "Engineering Manager")

        expect(described_class.sure?(revealed, existing, revealed: true)).to be(false)
      end

      it "is not sure of clearly different titles" do
        revealed = opportunity(agency: harbor, title: "Platform Lead")

        expect(described_class.sure?(revealed, opportunity, revealed: true)).to be(false)
      end
    end
  end

  describe "a merge and its undo" do
    let(:email) { Email.create!(email_attributes(subject: "Same role again")) }
    let(:first_email) { Email.create!(email_attributes(subject: "Thanks for applying")) }
    let(:second_email) { Email.create!(email_attributes(subject: "Recruiter outreach")) }
    let(:jo) { contact("Jo Park") }
    let(:sam) { contact("Sam Lee") }
    let(:screen_at) { 3.days.from_now.change(usec: 0) }

    let!(:kept) do
      opportunity(stage: "screening", role_location: "Berlin").tap do |opportunity|
        [ first_email, email ].each { OpportunityEmail.create!(opportunity:, email: _1) }
        opportunity.participants.create!(contact: jo, part: :recruiter)
        opportunity.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: screen_at)
      end
    end
    let!(:other) do
      opportunity(role_compensation: "€120k").tap do |opportunity|
        [ second_email, email ].each { OpportunityEmail.create!(opportunity:, email: _1) }
        opportunity.participants.create!(contact: jo, part: :recruiter)
        opportunity.participants.create!(contact: sam, part: :hiring_manager)
        opportunity.interviews.create!(kind: :other, status: :scheduled, starts_at: screen_at, notes: "Bring a laptop")
        opportunity.interviews.create!(kind: :technical, status: :proposed)
        opportunity.edit_by_hand!("role_location", "Remote")
      end
    end

    def merge!
      described_class.merge_if_sure!(other, kept, revealed: false, email:)
    end

    it "keeps the one further along, takes everything from both, and leaves a Flag" do
      merge = merge!

      expect(merge).to have_attributes(kept:, other:, automatic: true, email:)
      kept.reload
      expect(other.reload.merged_into).to eq(kept)
      expect(kept.emails).to contain_exactly(first_email, second_email, email)
      expect(kept.participants.map { [ _1.contact, _1.part ] }).to contain_exactly([ jo, "recruiter" ], [ sam, "hiring_manager" ])
      expect(kept.interviews.map(&:kind)).to contain_exactly("phone_screen", "technical")
      expect(kept.role_compensation).to eq("€120k")
      expect(Flag.sole).to have_attributes(record: merge, change_kind: "merged", reason: "automatic_merge", email:,
                                           opportunity: kept, state: "open")
    end

    it "keeps the value the owner locked on the side that would otherwise lose it, with the other as a Suggested change" do
      merge = merge!

      expect(kept.reload.role_location).to eq("Remote")
      expect(kept).to be_locked_field("role_location")
      expect(kept.suggested_changes.sole).to have_attributes(field_name: "role_location", proposed_value: "Berlin", merge:)
    end

    it "makes a Suggested change, not a Merge suggestion, when both sides locked a field with different values" do
      kept.edit_by_hand!("role_location", "Berlin")

      merge = merge!

      expect(kept.reload).to have_attributes(role_location: "Berlin", locked_field_names: [ "role_location" ])
      expect(kept.suggested_changes.sole).to have_attributes(field_name: "role_location", proposed_value: "Remote", merge:)
      expect(MergeSuggestion.count).to eq(0)
    end

    it "marks the pair's open Merge suggestion merged" do
      MergeSuggestion.suggest!(kept, other, reason: :similar_role)

      merge!

      expect(MergeSuggestion.sole).to be_merged
    end

    describe "undoing its Flag" do
      it "splits the two apart, giving the merged-away one back what it had" do
        merge!
        Flag.sole.undo!

        kept.reload
        other.reload
        expect(other.merged_into).to be_nil
        expect(other.emails).to contain_exactly(second_email, email)
        expect(kept.emails).to contain_exactly(first_email, email)
        expect(other.participants.map { [ _1.contact, _1.part ] }).to contain_exactly([ jo, "recruiter" ], [ sam, "hiring_manager" ])
        expect(kept.participants.map { [ _1.contact, _1.part ] }).to contain_exactly([ jo, "recruiter" ])
        expect(other.interviews.map(&:kind)).to contain_exactly("other", "technical")
        expect(other.interviews.find_by(kind: "other")).to have_attributes(starts_at: screen_at, notes: "Bring a laptop")
        expect(kept.interviews.map(&:kind)).to contain_exactly("phone_screen")
        expect(other.stage_changes.map(&:to_stage)).to eq([ "applied" ])
        expect(kept).to have_attributes(role_location: "Berlin", role_compensation: nil)
        expect(kept).not_to be_locked_field("role_location")
        expect(other).to be_locked_field("role_location")
        expect(Flag.sole).to be_undone
        expect(Merge.sole).to be_undone
      end

      it "leaves what arrived since on the kept one, and a field changed since as it is" do
        merge!
        later = Email.create!(email_attributes(subject: "Next steps"))
        OpportunityEmail.create!(opportunity: kept, email: later)
        kept.reload.edit_by_hand!("role_compensation", "€130k")

        Flag.sole.undo!

        expect(kept.reload.emails).to include(later)
        expect(other.reload.emails).not_to include(later)
        expect(kept.role_compensation).to eq("€130k")
      end

      it "records the pair as not the same, so it is never merged automatically again" do
        merge!
        Flag.sole.undo!

        expect(MergeSuggestion.sole).to have_attributes(records: [ kept, other ], state: "not_same")
        expect(described_class.merge_if_sure!(kept.reload, other.reload, revealed: false)).to be_nil
      end

      it "gives back the merged-away one's Merge suggestions with third Opportunities" do
        third = opportunity(title: "Software Engineer")
        MergeSuggestion.suggest!(other, third, reason: :similar_role)

        merge!
        expect(MergeSuggestion.open.sole.records).to contain_exactly(kept, third)
        Flag.sole.undo!

        expect(MergeSuggestion.open.sole.records).to contain_exactly(other, third)
      end

      it "is refused once the kept one has itself been merged away" do
        merge!
        further = opportunity(stage: "interviewing")
        HandMerge.new(further, kept.reload).merge!

        expect { Flag.sole.undo! }.to raise_error(Flag::CannotUndo, /merged into another Opportunity/)
        expect(other.reload.kept_opportunity).to eq(further)
        expect(Flag.sole.opportunity).to eq(further)
      end
    end
  end

  describe ".sweep_open_suggestions!" do
    it "merges the open suggestions it is sure of and leaves the rest open" do
      same = [ opportunity, opportunity(title: "Sr Software Engineer") ]
      similar = [ opportunity(title: "Data Engineer", company: Company.create!(name: "Globex")), nil ]
      similar[1] = opportunity(title: "Senior Data Engineer", company: similar[0].company)
      MergeSuggestion.suggest!(*same, reason: :similar_role)
      MergeSuggestion.suggest!(*similar, reason: :similar_role)

      described_class.sweep_open_suggestions!

      expect(same.map { _1.reload.merged_into_id }.compact).to eq([ same.first.id ])
      expect(MergeSuggestion.find_by(record: same.first)).to be_merged
      expect(MergeSuggestion.find_by(record: similar.first)).to be_open
      expect(Flag.sole.reason).to eq("automatic_merge")
    end
  end
end
