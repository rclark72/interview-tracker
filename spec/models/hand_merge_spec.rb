require "rails_helper"

RSpec.describe HandMerge do
  let(:northwind) { Company.create!(name: "Northwind Freight") }
  let(:harbor) { Agency.create!(name: "Harborline Talent") }

  def contact(name, address = nil)
    Contact.new(name:).tap { _1.add_address(address) if address }.tap(&:save!)
  end

  describe "two Opportunities" do
    let(:first_email) { Email.create!(email_attributes(subject: "Thanks for applying")) }
    let(:second_email) { Email.create!(email_attributes(subject: "Recruiter outreach")) }
    let(:shared_email) { Email.create!(email_attributes(subject: "Both of them")) }
    let(:jo) { contact("Jo Park", "jo@northwind.example") }
    let(:sam) { contact("Sam Lee") }

    let!(:kept) do
      Opportunity.start!(stage: "applied", company: northwind, role_title: "Staff Engineer",
                         role_location: "Berlin").tap do |opportunity|
        [ first_email, shared_email ].each { OpportunityEmail.create!(opportunity:, email: _1) }
        opportunity.participants.create!(contact: jo, part: :recruiter)
        opportunity.interviews.create!(kind: :phone_screen, status: :done, starts_at: 2.days.ago)
      end
    end
    let!(:other) do
      Opportunity.start!(stage: "screening", agency: harbor, role_title: "Staff Software Engineer",
                         role_compensation: "€120k").tap do |opportunity|
        [ second_email, shared_email ].each { OpportunityEmail.create!(opportunity:, email: _1) }
        opportunity.participants.create!(contact: jo, part: :recruiter)
        opportunity.participants.create!(contact: sam, part: :hiring_manager)
        opportunity.interviews.create!(kind: :technical, status: :proposed)
      end
    end

    it "lists only the fields that differ, with both values and the one the Merge keeps" do
      differences = described_class.new(kept, other).differences

      expect(differences.map(&:field)).to eq(%w[company agency role_title role_location role_compensation])
      expect(differences.find { _1.field == "role_title" })
        .to have_attributes(kept_value: "Staff Engineer", other_value: "Staff Software Engineer", takes_other: false)
      expect(differences.find { _1.field == "role_compensation" }).to have_attributes(takes_other: true)
    end

    it "keeps every Email, Interview, Participant and Stage change from both sides" do
      described_class.new(kept, other).merge!

      kept.reload
      expect(kept.emails).to contain_exactly(first_email, second_email, shared_email)
      expect(kept.interviews.map(&:kind)).to contain_exactly("phone_screen", "technical")
      expect(kept.participants.map { [ _1.contact, _1.part ] })
        .to contain_exactly([ jo, "recruiter" ], [ sam, "hiring_manager" ])
      expect(kept.stage_changes.map(&:to_stage)).to contain_exactly("applied", "screening", "screening")
      expect(other.reload.merged_into).to eq(kept)
      expect(Opportunity.unmerged).to eq([ kept ])
    end

    it "keeps its filled values, takes the other's where its own are empty, and makes each conflict a Suggested change" do
      merge = described_class.new(kept, other).merge!

      expect(kept.reload).to have_attributes(role_title: "Staff Engineer", role_location: "Berlin",
                                             role_compensation: "€120k", company: northwind, agency: harbor,
                                             stage: "screening")
      expect(kept.suggested_changes.map { [ _1.field_name, _1.proposed, _1.merge, _1.email ] })
        .to contain_exactly([ "role_title", "Staff Software Engineer", merge, nil ])
      expect(kept.suggested_changes.sole).to be_open
    end

    it "makes the other's Company a Suggested change that puts it on the one that carries on when used" do
      quarry = Company.create!(name: "Quarry Labs")
      other.update!(company: quarry)

      described_class.new(kept, other).merge!

      change = kept.reload.suggested_changes.find_by!(field_name: "company")
      expect(change.proposed).to eq(quarry)
      change.use!
      expect(kept.reload.company).to eq(quarry)
    end

    it "keeps a Locked field's value when the owner locked it on the other side" do
      other.edit_by_hand!(:role_title, "Staff Software Engineer")

      described_class.new(kept, other).merge!

      expect(kept.reload).to have_attributes(role_title: "Staff Software Engineer", locked_field_names: [ "role_title" ])
      expect(kept.suggested_changes.sole).to have_attributes(field_name: "role_title", proposed_value: "Staff Engineer")
    end

    it "keeps a Locked field the owner cleared empty, with the other's value as a Suggested change" do
      kept.edit_by_hand!(:role_compensation, "")

      merge = described_class.new(kept, other)
      expect(merge.filled.map(&:field)).not_to include("role_compensation")
      merge.merge!

      expect(kept.reload).to have_attributes(role_compensation: nil, locked_field_names: [ "role_compensation" ])
      expect(kept.suggested_changes.find_by!(field_name: "role_compensation")).to have_attributes(proposed_value: "€120k")
    end

    it "keeps its own value when both sides locked the field, with the other's as a Suggested change" do
      kept.edit_by_hand!(:role_title, "Staff Engineer")
      other.edit_by_hand!(:role_title, "Staff Software Engineer")

      described_class.new(kept, other).merge!

      expect(kept.reload).to have_attributes(role_title: "Staff Engineer", locked_field_names: [ "role_title" ])
      expect(kept.suggested_changes.sole).to have_attributes(field_name: "role_title", proposed_value: "Staff Software Engineer")
    end

    it "keeps the Stage furthest along, with no Suggested change" do
      merge = described_class.new(kept, other)
      expect(merge.stage_difference).to have_attributes(kept_value: "applied", other_value: "screening", takes_other: true)

      merge.merge!

      expect(kept.reload.stage).to eq("screening")
      expect(kept.stage_changes.last).to have_attributes(from_stage: "applied", to_stage: "screening", cause: "by_hand")
      expect(kept.suggested_changes.for_field("stage")).to be_empty
    end

    describe ".between" do
      it "carries on with the Opportunity furthest along, whichever is named first" do
        expect(described_class.between(kept, other)).to have_attributes(kept: other, other: kept)
        expect(described_class.between(other, kept)).to have_attributes(kept: other, other: kept)
      end

      it "carries on with the older Opportunity when both are as far along" do
        StageChanges.by_hand!(other, "applied")

        expect(described_class.between(other, kept)).to have_attributes(kept:, other:)
      end

      it "carries on with the first of two Companies" do
        freight = Company.create!(name: "Northwind Freight GmbH")

        expect(described_class.between(freight, northwind)).to have_attributes(kept: freight, other: northwind)
      end
    end

    it "keeps the kept Stage when it is the furthest along" do
      expect(described_class.new(other, kept).stage_difference.takes_other).to be(false)
    end

    it "counts Rejected and Withdrawn as furthest along" do
      StageChanges.by_hand!(kept, "rejected")

      expect(described_class.new(other, kept).stage_difference.takes_other).to be(true)
    end

    it "counts Ghosted as just short of the Stage it came from" do
      kept.record_stage_change!("interviewing", cause: :by_hand, at: 2.days.ago)
      kept.record_stage_change!("ghosted", cause: :quiet_period, at: 1.day.ago)

      expect(described_class.new(other, kept).stage_difference.takes_other).to be(true)
      StageChanges.by_hand!(other, "interviewing")
      expect(described_class.new(other, kept).stage_difference.takes_other).to be(false)
    end

    it "keeps the review items about either side" do
      flag = Flag.create!(record: other, email: second_email, change_kind: :created, reason: :new_agency)
      change = other.suggested_changes.create!(field_name: "role_level", proposed_value: "Staff", email: second_email)

      described_class.new(kept, other).merge!

      expect(flag.reload.record).to eq(kept)
      expect(change.reload.record).to eq(kept)
    end

    it "keeps the locks from both sides" do
      kept.edit_by_hand!(:role_title, "Staff Engineer")
      other.edit_by_hand!(:role_compensation, "€120k")
      kept.edit_by_hand!(:role_location, "Berlin")

      described_class.new(kept, other).merge!

      expect(kept.reload.locked_field_names).to contain_exactly("role_title", "role_compensation", "role_location")
    end

    it "keeps the other side's lock on a field whose value is the same on both sides" do
      kept.update!(role_level: "Staff")
      other.edit_by_hand!(:role_level, "Staff")

      described_class.new(kept, other).merge!

      expect(kept.reload.locked_field_names).to include("role_level")
    end

    it "answers the pair's Merge suggestion and carries the other side's suggestions over" do
      third = Opportunity.start!(stage: "applied", company: northwind)
      fourth = Opportunity.start!(stage: "applied", company: northwind)
      pair = MergeSuggestion.suggest!(kept, other, reason: :similar_role)
      carried = MergeSuggestion.suggest!(other, third, reason: :similar_role)
      MergeSuggestion.suggest!(kept, fourth, reason: :similar_role)
      doubled = MergeSuggestion.suggest!(other, fourth, reason: :similar_role)

      described_class.new(kept, other).merge!

      expect(pair.reload).to be_merged
      expect(carried.reload.records).to contain_exactly(kept, third)
      expect(MergeSuggestion.exists?(doubled.id)).to be(false)
      expect(MergeSuggestion.open.involving(other)).to be_empty
    end

    it "sends Opportunities merged into the other side on to the kept one" do
      earlier = Opportunity.start!(stage: "applied")
      described_class.new(other, earlier).merge!

      described_class.new(kept, other).merge!

      expect(earlier.reload.merged_into).to eq(kept)
    end

    it "never merges an Opportunity already merged away" do
      described_class.new(kept, other).merge!

      expect { described_class.new(kept, other.reload) }.to raise_error(HandMerge::NotMergeable)
    end
  end

  describe "two Companies" do
    let!(:kept) { Company.create!(name: "Northwind").tap { _1.add_domain("northwind.example") && _1.save! } }
    let!(:other) { Company.create!(name: "Northwind Freight").tap { _1.add_domain("northwindfreight.example") && _1.save! } }

    it "keeps every Opportunity, Contact, domain and Flag of both" do
      mine = Opportunity.start!(company: kept, role_title: "Staff Engineer")
      theirs = Opportunity.start!(company: other, role_title: "Platform Lead")
      jo = contact("Jo Park").tap { _1.update!(employer: other) }
      flag = Flag.create!(record: other, email: Email.create!(email_attributes), change_kind: :created, reason: :new_company)

      merge = described_class.new(kept, other).merge!

      expect(kept.reload).to have_attributes(name: "Northwind")
      expect(SuggestedChange.sole).to have_attributes(record: kept, field_name: "name", proposed_value: "Northwind Freight", merge:)
      expect(kept.opportunities).to contain_exactly(mine, theirs)
      expect(kept.domain_names).to contain_exactly("northwind.example", "northwindfreight.example")
      expect(jo.reload.employer).to eq(kept)
      expect(flag.reload.record).to eq(kept)
      expect(other.reload.merged_into).to eq(kept)
      expect(Company.for_domain("northwindfreight.example")).to eq(kept)
    end

    it "lists only the fields that differ" do
      expect(described_class.new(kept, other).differences.map(&:field)).to eq(%w[name])
    end

    it "looks the kept Company's profile up again only once an LLM key is saved, as for a new Company" do
      expect { described_class.new(kept, other).merge! }.not_to have_enqueued_job(LookUpCompanyProfileJob)
      expect(CompanyProfile.count).to eq(0)

      llm_setting
      merge = Merge.sole
      expect { merge.undo! }.to have_enqueued_job(LookUpCompanyProfileJob).with(kept)
    end
  end

  describe "two Contacts" do
    let(:opportunity) { Opportunity.start!(company: northwind) }
    let!(:kept) { contact("Jo Park", "jo@northwind.example") }
    let!(:other) { contact("Joanna Park", "joanna@gmail.example").tap { _1.update!(employer: harbor) } }

    it "keeps every address, Participant and Interview of both" do
      opportunity.participants.create!(contact: kept, part: :recruiter)
      opportunity.participants.create!(contact: other, part: :recruiter)
      opportunity.participants.create!(contact: other, part: :interviewer)
      screen = opportunity.interviews.create!(kind: :phone_screen, status: :proposed)
      technical = opportunity.interviews.create!(kind: :technical, status: :proposed)
      screen.contacts << kept << other
      technical.contacts << other

      described_class.new(kept, other).merge!

      kept.reload
      expect(kept).to have_attributes(name: "Jo Park", employer: harbor)
      expect(SuggestedChange.sole).to have_attributes(record: kept, field_name: "name", proposed_value: "Joanna Park")
      expect(kept.addresses.map(&:address)).to contain_exactly("jo@northwind.example", "joanna@gmail.example")
      expect(kept.participants.map(&:part)).to contain_exactly("recruiter", "interviewer")
      expect(kept.interviews).to contain_exactly(screen, technical)
      expect(Contact.for_address("joanna@gmail.example")).to eq(kept)
      expect(other.reload.merged_into).to eq(kept)
    end

    it "keeps the LinkedIn URLs either was said not to be, each once" do
      kept.rejected_linkedin_urls.create!(linkedin_url: "https://www.linkedin.com/in/fixture-1")
      other.rejected_linkedin_urls.create!(linkedin_url: "https://www.linkedin.com/in/fixture-1")
      other.rejected_linkedin_urls.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2")

      described_class.new(kept, other).merge!

      expect(kept.reload.rejected_linkedin_urls.pluck(:linkedin_url))
        .to contain_exactly("https://www.linkedin.com/in/fixture-1", "https://www.linkedin.com/in/fixture-2")
    end

    it "lists only the fields that differ, with both values" do
      differences = described_class.new(kept, other).differences

      expect(differences.map(&:field)).to eq(%w[name employer])
      expect(differences.last).to have_attributes(kept_value: nil, other_value: harbor, takes_other: true)
    end
  end

  it "merges only two records of one kind" do
    expect { described_class.new(northwind, harbor) }.to raise_error(HandMerge::NotMergeable)
    expect { described_class.new(northwind, northwind) }.to raise_error(HandMerge::NotMergeable)
  end
end
