require "rails_helper"

# The Merge suggestions the tracker makes for Companies, Agencies and Contacts on its own
# (docs/adr/0004-every-merge-automatic-and-undoable.md).
RSpec.describe LikelyDuplicates do
  def suggested_pairs = MergeSuggestion.open.map { |suggestion| [ suggestion.records.map(&:display_name).sort, suggestion.reason ] }

  describe "Companies and Agencies" do
    it "suggests two Companies when every word of one name is in the other, legal suffixes aside" do
      acme = Company.create!(name: "Acme, Inc.")
      robotics = Company.create!(name: "Acme Robotics LLC")
      Company.create!(name: "Globex")

      expect(MergeSuggestion.open.sole).to have_attributes(records: [ acme, robotics ], reason: MergeSuggestion::REASONS[:close_names])
    end

    it "suggests two Agencies the same way, but never a Company and an Agency" do
      Agency.create!(name: "Hays")
      Agency.create!(name: "Hays Recruitment")
      Company.create!(name: "Hays Technology")

      expect(suggested_pairs).to eq([ [ [ "Hays", "Hays Recruitment" ], MergeSuggestion::REASONS[:close_names] ] ])
    end

    it "suggests when a rename brings two close, and not when only part of a word matches" do
      Company.create!(name: "Acme")
      other = Company.create!(name: "Acmes Robotics")
      expect(MergeSuggestion.count).to eq(0)

      other.rename_by_hand!("Acme Robotics")

      expect(MergeSuggestion.open.count).to eq(1)
    end

    it "suggests for a name given earlier in a transaction that saves the Company again" do
      Company.create!(name: "Acme")

      Company.transaction do
        robotics = Company.create!(name: "Acme Robotics")
        robotics.update!(updated_at: 1.minute.from_now)
      end

      expect(MergeSuggestion.open.count).to eq(1)
    end

    it "leaves out a Company merged away" do
      acme = Company.create!(name: "Acme")
      HandMerge.new(Company.create!(name: "Globex"), acme).merge!

      Company.create!(name: "Acme Robotics")

      expect(MergeSuggestion.open).to be_empty
    end

    it "never suggests a pair the owner called not the same again" do
      Company.create!(name: "Acme")
      robotics = Company.create!(name: "Acme Robotics")
      MergeSuggestion.sole.not_the_same!

      robotics.rename_by_hand!("Acme Robotics Group")

      expect(MergeSuggestion.sole).to be_not_same
    end
  end

  describe "Contacts" do
    let(:acme) { Company.create!(name: "Acme") }

    it "suggests two at one Company with the same first name when one is known by first name only" do
      sarah = Contact.create!(name: "Sarah", employer: acme)
      chen = Contact.create!(name: "sarah Chen", employer: acme)
      Contact.create!(name: "Sarah Lee", employer: acme)
      Contact.create!(name: "Sarah", employer: Company.create!(name: "Globex"))

      expect(MergeSuggestion.open.map(&:records)).to contain_exactly([ sarah, chen ], [ sarah, Contact.find_by(name: "Sarah Lee") ])
      expect(MergeSuggestion.open.map(&:reason).uniq).to eq([ MergeSuggestion::REASONS[:same_first_name] ])
    end

    it "suggests once a Contact known by first name only turns out to work at the same Agency" do
      hays = Agency.create!(name: "Hays")
      Contact.create!(name: "Priya Shah", employer: hays)
      priya = Contact.create!(name: "Priya")
      expect(MergeSuggestion.count).to eq(0)

      priya.update!(employer: hays)

      expect(MergeSuggestion.open.sole.records.map(&:name)).to eq([ "Priya Shah", "Priya" ])
    end

    it "suggests two with the same full name at one Company whose confirmed Contact profiles differ" do
      first = Contact.create!(name: "Jo Park", employer: acme)
      second = Contact.create!(name: "Jo Park", employer: Company.create!(name: "Globex"))
      first.create_profile!(linkedin_url: "https://www.linkedin.com/in/jo-park", slug: "jo-park", status: :found)
      second.create_profile!(linkedin_url: "https://www.linkedin.com/in/jo-park-2", slug: "jo-park-2", status: :found)
      expect(MergeSuggestion.count).to eq(0)

      second.update!(employer: acme)

      expect(MergeSuggestion.open.sole).to have_attributes(records: [ first, second ], reason: MergeSuggestion::REASONS[:different_profiles])
    end

    it "suggests nothing for the same full name while one of the two has no confirmed Contact profile: they merge instead" do
      first = Contact.create!(name: "Jo Park", employer: acme)
      first.create_profile!(linkedin_url: "https://www.linkedin.com/in/jo-park", slug: "jo-park", status: :found)
      Contact.create!(name: "Jo Park", employer: acme)
      Contact.create!(name: "Jo Park", employer: acme).create_profile!(linkedin_url: "https://www.linkedin.com/in/jp", slug: "jp", status: :not_found)

      expect(MergeSuggestion.count).to eq(0)
      expect(Merge.where(kept: first).count).to eq(2)
    end

    it "suggests two who come to share a Company once their Companies are merged, and drops it if the Merge is undone" do
      sarah = Contact.create!(name: "Sarah", employer: acme)
      chen = Contact.create!(name: "Sarah Chen", employer: Company.create!(name: "Initech"))

      merge = HandMerge.new(acme, chen.employer).merge!

      expect(MergeSuggestion.open.sole).to have_attributes(records: [ sarah, chen ], reason: MergeSuggestion::REASONS[:same_first_name])

      merge.undo!

      expect(MergeSuggestion.open).to be_empty
    end

    it "suggests two who come to share an Agency once their Agencies are merged" do
      hays = Agency.create!(name: "Hays")
      priya = Contact.create!(name: "Priya", employer: hays)
      shah = Contact.create!(name: "Priya Shah", employer: Agency.create!(name: "Hays Recruitment"))

      HandMerge.new(hays, shah.employer).merge!

      expect(MergeSuggestion.open.sole.records).to eq([ priya, shah ])
    end
  end
end
