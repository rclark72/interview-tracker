require "rails_helper"

RSpec.describe MergeSuggestion do
  let!(:first) { Opportunity.start! }
  let!(:second) { Opportunity.start! }

  it "keeps each pair once, lower id first, in either order" do
    suggestion = described_class.suggest!(second, first, reason: :similar_role)

    expect(suggestion).to have_attributes(record: first, other_record: second, state: "open",
                                         reason: "Same Company, similar Role titles")
    expect(described_class.suggest!(first, second, reason: :revealed_company)).to be_nil
    expect(described_class.involving(second)).to eq([ suggestion ])
  end

  it "never pairs a record with itself" do
    expect(described_class.suggest!(first, first, reason: :similar_role)).to be_nil
    expect(described_class.new(record: first, other_record: first, reason: "Similar")).not_to be_valid
  end

  it "goes when either Opportunity is deleted" do
    described_class.suggest!(first, second, reason: :similar_role)

    expect { second.destroy! }.to change(described_class, :count).by(-1)
  end

  it "names two Companies, two Agencies or two Contacts, never two of different kinds" do
    # Names far apart, so that nothing is suggested on its own first.
    acme = Company.create!(name: "Acme")
    robotics = Company.create!(name: "Globex")
    hays = Agency.create!(name: "Hays")
    sarah = Contact.create!(name: "Sarah")
    sarah_chen = Contact.create!(name: "Sarah Chen")

    expect(described_class.suggest!(robotics, acme, reason: :close_names)).to have_attributes(records: [ acme, robotics ])
    expect(described_class.suggest!(sarah, sarah_chen, reason: :same_first_name)).to have_attributes(records: [ sarah, sarah_chen ])
    expect { described_class.suggest!(acme, hays, reason: :close_names) }.to raise_error(ArgumentError)
    expect(described_class.new(record: acme, other_record: hays, reason: "Close")).not_to be_valid
    expect(described_class.involving(acme).sole.other_record).to eq(robotics)
  end

  it "keeps two records of different kinds with the same id apart" do
    company = Company.create!(name: "Acme")
    contact = Contact.create!(name: "Sarah")
    other_company = Company.create!(name: "Globex")
    other_contact = Contact.create!(name: "Sarah Chen")
    described_class.suggest!(company, other_company, reason: :close_names)

    expect(described_class.suggest!(contact, other_contact, reason: :same_first_name)).to be_present
    expect(described_class.involving(contact).sole.records).to eq([ contact, other_contact ].sort_by(&:id))
  end

  it "never suggests a pair called not the same, nor one whose Merge was undone" do
    jo = Contact.create!(name: "Jo")
    jo_park = Contact.create!(name: "Jo Park")
    described_class.suggest!(jo, jo_park, reason: :same_first_name).not_the_same!

    expect(Merge.not_same?(jo_park, jo)).to be(true)

    acme = Company.create!(name: "Acme")
    labs = Company.create!(name: "Globex")
    HandMerge.new(acme, labs).merge!.undo!

    expect(described_class.suggest!(acme, labs, reason: :close_names)).to be_nil
  end

  it "goes when either Company is deleted" do
    acme = Company.create!(name: "Acme")
    described_class.suggest!(acme, Company.create!(name: "Globex"), reason: :close_names)

    expect { acme.destroy! }.to change(described_class, :count).by(-1)
  end
end
