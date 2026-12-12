require "rails_helper"

# Two Contacts merge on their own, with a Flag, when the tracker is sure they are one person
# (docs/adr/0004-every-merge-automatic-and-undoable.md; contact profiles spec, section 8).
RSpec.describe AutomaticContactMerge do
  include ActiveJob::TestHelper

  let(:acme) { Company.create!(name: "Acme") }

  def confirmed_profile(contact, slug, status: :found)
    contact.create_profile!(linkedin_url: "https://www.linkedin.com/in/#{slug}", slug:, status:)
  end

  def merge_flag = Flag.find_by(change_kind: :merged, reason: :automatic_merge)

  describe "the same full name at one Company or Agency" do
    it "merges someone writing from a second address into the one known first, with a Flag" do
      jo = Contact.create!(name: "Jo Park", employer: acme).tap { _1.add_address("jo@acme.example") && _1.save! }
      second = Contact.new(name: "jo  park", employer: acme).tap { _1.add_address("jpark@acme.example") }
      second.save!

      expect(second.reload.merged_into).to eq(jo)
      expect(jo.reload.addresses.map(&:address)).to contain_exactly("jo@acme.example", "jpark@acme.example")
      merge = Merge.sole
      expect(merge).to have_attributes(kept: jo, other: second, automatic: true)
      expect(merge_flag).to have_attributes(record: merge, state: "open")
    end

    it "merges a Contact known by name only once the same person turns up with an address" do
      hays = Agency.create!(name: "Hays")
      by_name = Contact.create!(name: "Priya Shah", employer: hays)

      with_address = Contact.new(name: "Priya Shah").tap { _1.add_address("priya@hays.example") }
      with_address.save!
      expect(Merge.count).to eq(0)

      with_address.update!(employer: hays)

      expect(with_address.reload.merged_into).to eq(by_name)
      expect(by_name.reload.addresses.map(&:address)).to eq([ "priya@hays.example" ])
    end

    it "merges when only one of the two has a confirmed Contact profile, keeping it" do
      first = Contact.create!(name: "Jo Park", employer: acme)
      profile = confirmed_profile(Contact.create!(name: "Jo Park", employer: Company.create!(name: "Globex")), "jo-park")

      profile.contact.update!(employer: acme)

      expect(first.reload.profile).to eq(profile)
      expect(Merge.sole.other).to eq(profile.contact)
    end

    it "leaves a first name alone, other Companies, and a Company beside an Agency" do
      hays = Agency.create!(name: "Hays")
      Contact.create!(name: "Jo", employer: acme)
      Contact.create!(name: "Jo", employer: acme)
      Contact.create!(name: "Jo Park", employer: acme)
      Contact.create!(name: "Jo Park", employer: Company.create!(name: "Globex"))
      Contact.create!(name: "Jo Park", employer: hays)
      Contact.create!(name: "Jo Park")

      expect(Merge.count).to eq(0)
    end

    it "never merges two whose confirmed Contact profiles differ, and suggests them instead" do
      first = Contact.create!(name: "Jo Park", employer: Company.create!(name: "Globex"))
      second = Contact.create!(name: "Jo Park", employer: acme)
      confirmed_profile(first, "jo-park")
      confirmed_profile(second, "jo-park-2")

      first.update!(employer: acme)

      expect(Merge.count).to eq(0)
      expect(MergeSuggestion.open.sole).to have_attributes(records: [ first, second ], reason: MergeSuggestion::REASONS[:different_profiles])
    end

    it "merges two brought to one Company by a Merge of their Companies, and keeps that merge when the Companies' is undone" do
      acme_inc = Company.create!(name: "Acme Robotics")
      jo = Contact.create!(name: "Jo Park", employer: acme)
      second = Contact.new(name: "Jo Park", employer: acme_inc).tap { _1.add_address("jpark@acme.example") }
      second.save!
      expect(Merge.count).to eq(0)

      company_merge = HandMerge.new(acme, acme_inc).merge!

      expect(second.reload.merged_into).to eq(jo)
      contact_merge = Merge.find_by!(kept: jo)
      expect(contact_merge).to have_attributes(other: second, automatic: true)
      expect(merge_flag.record).to eq(contact_merge)

      company_merge.reload.undo!

      expect(acme_inc.reload.merged_into).to be_nil
      expect(contact_merge.reload).to be_merged
      expect(second.reload.merged_into).to eq(jo)
      expect(jo.reload.addresses.map(&:address)).to eq([ "jpark@acme.example" ])
      expect(merge_flag.reload.state).to eq("open")
    end

    it "never merges a pair again once a Merge of the two was undone" do
      first = Contact.create!(name: "Jo Park", employer: acme)
      second = Contact.create!(name: "Jo Park", employer: acme)
      merge_flag.undo!

      second.reload.update!(name: "Jo  Park")
      first.reload.update!(employer: acme, name: "Jo Park ")

      expect(second.reload.merged_into).to be_nil
      expect(Merge.sole).to be_undone
    end
  end

  describe "the same confirmed Contact profile" do
    it "merges a Contact with the one whose Contact profile is pasted for them, that profile settled" do
      avery = Contact.create!(name: "Avery Xu", employer: acme)
      shared = confirmed_profile(avery, "fixture-1")
      blake = Contact.create!(name: "Avery Blake", employer: Company.create!(name: "Globex"))
      confirmed_profile(blake, "fixture-9", status: :not_found)

      pasted = ContactProfile.paste!(blake, "https://uk.linkedin.com/in/fixture-1/")

      expect(pasted.profile).to eq(shared)
      expect(pasted.merge).to have_attributes(kept: avery, other: blake, automatic: true)
      expect(blake.reload.merged_into).to eq(avery)
      expect(avery.reload.profile).to eq(shared)
      expect(merge_flag.record).to eq(pasted.merge)
    end

    it "never merges when the Contact it is pasted for has a different confirmed Contact profile: offers the merge, " \
       "throwing nothing away" do
      avery = Contact.create!(name: "Avery Xu", employer: acme)
      shared = confirmed_profile(avery, "fixture-1")
      blake = Contact.create!(name: "Avery Blake", employer: acme)
      own = confirmed_profile(blake, "fixture-2")

      expect { ContactProfile.paste!(blake, shared.linkedin_url) }
        .to raise_error(ContactProfile::TakenByAnotherContact) { expect(_1.profile).to eq(shared) }
      expect(Merge.count).to eq(0)
      expect(blake.reload.profile).to eq(own)
      expect(avery.reload.profile).to eq(shared)
    end

    it "refuses, offering the merge, for two called not the same" do
      avery = Contact.create!(name: "Avery Xu", employer: acme)
      shared = confirmed_profile(avery, "fixture-1")
      blake = Contact.create!(name: "Avery Blake", employer: acme)
      MergeSuggestion.suggest!(avery, blake, reason: :same_first_name).not_the_same!

      expect { ContactProfile.paste!(blake, shared.linkedin_url) }.to raise_error(ContactProfile::TakenByAnotherContact)
      expect(Merge.count).to eq(0)
    end

    it "refuses a paste for a Contact merged away since, without offering a merge" do
      avery = Contact.create!(name: "Avery Xu", employer: acme)
      shared = confirmed_profile(avery, "fixture-1")
      blake = Contact.create!(name: "Avery Blake", employer: acme)
      HandMerge.new(Contact.create!(name: "Blake Avery", employer: acme), blake).merge!

      expect { ContactProfile.paste!(blake.reload, shared.linkedin_url) }.to raise_error(ContactProfile::Refused) { |refusal|
        expect(refusal).not_to be_a(ContactProfile::TakenByAnotherContact)
      }
      expect(Merge.count).to eq(1)
    end
  end

  describe "undoing it" do
    it "gives the merged-away Contact back their Participants and their places on Interviews" do
      opportunity = Opportunity.start!(stage: "interviewing", company: acme)
      jo = Contact.create!(name: "Jo Park", employer: acme)
      interview = Interview.create!(opportunity:, kind: :technical, status: :proposed, contacts: [ jo ])
      second = Contact.new(name: "Jo Park").tap { _1.add_address("jpark@acme.example") }
      second.save!
      Participant.create!(contact: second, opportunity:, part: :hiring_manager)
      other_interview = Interview.create!(opportunity:, kind: :onsite, status: :proposed, contacts: [ second ])

      second.update!(employer: acme)
      expect(jo.reload.participants.map(&:part)).to eq([ "hiring_manager" ])
      expect(jo.interviews).to contain_exactly(interview, other_interview)

      merge_flag.undo!

      expect(second.reload.merged_into).to be_nil
      expect(second.participants.map { [ _1.opportunity, _1.part ] }).to eq([ [ opportunity, "hiring_manager" ] ])
      expect(second.interviews).to eq([ other_interview ])
      expect(second.addresses.map(&:address)).to eq([ "jpark@acme.example" ])
      expect(jo.reload.participants).to be_empty
      expect(jo.interviews).to eq([ interview ])
      expect(merge_flag.reload).to be_undone
    end
  end
end
