require "rails_helper"

# Undoing a Merge gives the merged-away one back what it had (docs/adr/0004-every-merge-automatic-and-undoable.md;
# Glossary, Merge), including what the Merge did beyond moving rows: Interviews it folded into one
# (InterviewDuplicates) and a Contact's search it dropped (contact profiles spec, section 8).
RSpec.describe "Undoing a Merge" do
  include ActiveJob::TestHelper

  let(:company) { Company.create!(name: "Pinecrest Rentals") }
  let(:friday) { 3.days.from_now.change(usec: 0) }

  describe "of two Opportunities whose Interviews were folded into one" do
    let!(:kept) { Opportunity.start!(stage: "screening", company:, role_title: "Platform Lead") }
    let!(:other) { Opportunity.start!(stage: "applied", company:, role_title: "Staff Engineer") }

    it "gives the folded Interview back with its own Flags and Follow-ups, and takes them off the kept one" do
      invite = kept.interviews.create!(kind: :technical, status: :scheduled, starts_at: friday, calendar_uid: "uid", calendar_sequence: 1)
      copy = other.interviews.create!(kind: :technical, status: :scheduled, starts_at: friday, notes: "Bring questions")
      prep = other.follow_ups.create!(kind: :prep, source: :interview, interview: copy, what: "Prepare")
      flag = Flag.create!(record: copy, change_kind: "created", reason: "low_confidence", email: Email.create!(email_attributes))

      merge = HandMerge.new(kept, other).merge!
      expect(kept.reload.interviews).to eq([ invite ])

      merge.undo!

      back = other.reload.interviews.sole
      expect(back).to have_attributes(id: copy.id, notes: "Bring questions")
      expect(prep.reload).to have_attributes(opportunity: other, interview: back)
      expect(flag.reload.record).to eq(back)
      expect(invite.reload).to have_attributes(notes: nil, opportunity: kept)
      expect(invite.follow_ups).to be_empty
      expect(invite.flags).to be_empty
    end

    it "splits a proposed Interview folded on a guess, and leaves no fold Flag that would split it again" do
      pat = Contact.create!(name: "Pat Morrow", employer: company)
      screen = kept.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: friday, contacts: [ pat ])
      proposed = other.interviews.create!(kind: :phone_screen, status: :proposed, contacts: [ pat ])

      merge = HandMerge.new(kept, other).merge!
      expect(Flag.folded.open.map(&:record)).to eq([ screen ])

      merge.undo!

      expect(Flag.folded.open).to be_empty
      expect(kept.reload.interviews).to eq([ screen ])
      expect(other.reload.interviews.map(&:id)).to eq([ proposed.id ])
      expect(Interview.count).to eq(2)
    end
    it "leaves a fold the owner has split since from its Flag as it is" do
      pat = Contact.create!(name: "Pat Morrow", employer: company)
      screen = kept.interviews.create!(kind: :phone_screen, status: :scheduled, starts_at: friday, contacts: [ pat ])
      proposed = other.interviews.create!(kind: :phone_screen, status: :proposed, contacts: [ pat ])
      merge = HandMerge.new(kept, other).merge!
      Flag.folded.sole.undo!

      merge.undo!

      expect(kept.reload.interviews).to eq([ screen ])
      expect(other.reload.interviews.map(&:id)).to eq([ proposed.id ])
    end
  end

  describe "of two Contacts when the kept one has a confirmed Contact profile" do
    let!(:kept) { Contact.create!(name: "Avery Blake", employer: company) }
    let!(:other) { Contact.create!(name: "Avery J. Blake", employer: company) }

    it "gives the other Contact back their search and Possible matches" do
      kept.create_profile!(linkedin_url: "https://www.linkedin.com/in/fixture-1", slug: "fixture-1", status: :found)
      LinkedinSearch.create!(contact: other, status: :found, first_name: "Avery", last_name: "Blake")
      other.possible_matches.create!(linkedin_url: "https://www.linkedin.com/in/fixture-2", slug: "fixture-2")

      merge = HandMerge.new(kept, other).merge!
      expect(LinkedinSearch.count).to eq(0)

      merge.undo!

      expect(other.reload.linkedin_search).to have_attributes(status: "found", first_name: "Avery")
      expect(other.possible_matches.pluck(:slug)).to eq([ "fixture-2" ])
      expect(kept.reload.linkedin_search).to be_nil
    end
  end
end
