require "rails_helper"

# The one rule for matching a Company's or Agency's name (ADR 0004), through Company.named and
# Agency.named, named? and named_in?.
RSpec.describe OrganizationName do
  describe ".named" do
    it "finds a Company by name with case, punctuation and trailing legal suffixes aside" do
      acme = Company.create!(name: "Acme")
      bosch = Company.create!(name: "Robert Bosch GmbH")
      hp = Company.create!(name: "Hewlett-Packard Co., Ltd.")

      expect([ "Acme, Inc.", "ACME Inc", " acme. ", "Acme LLC" ].map { Company.named(_1) }).to all(eq(acme))
      expect(Company.named("robert bosch")).to eq(bosch)
      expect(Company.named("Hewlett Packard")).to eq(hp)
    end

    it "drops legal suffixes written with dots between their letters" do
      acme = Company.create!(name: "Acme")
      telefonica = Company.create!(name: "Telefonica")
      philips = Company.create!(name: "Philips")

      expect(Company.named("Acme L.L.C.")).to eq(acme)
      expect(Company.named("Telefonica, S.A.")).to eq(telefonica)
      expect(Company.named("Philips N.V.")).to eq(philips)
    end

    it "reads a lone & as and, and drops one left trailing by a legal suffix" do
      morgan = Company.create!(name: "Morgan Stanley & Co.")
      procter = Company.create!(name: "Procter & Gamble")
      bain = Company.create!(name: "Bain & Company")
      att = Company.create!(name: "AT&T")

      expect(Company.named("Morgan Stanley")).to eq(morgan)
      expect(Company.named("Procter and Gamble")).to eq(procter)
      expect(Company.named("bain and company")).to eq(bain)
      expect(Company.named("Bain")).to be_nil
      expect(Company.named("at&t inc")).to eq(att)
      expect(Company.named("AT T")).to be_nil
    end

    it "keeps words that are only legal suffixes when nothing else is left, and those inside a name" do
      inc = Company.create!(name: "Inc.")
      limited = Company.create!(name: "Limited Brands")

      expect(Company.named("INC")).to eq(inc)
      expect(Company.named("Brands")).to be_nil
      expect(Company.named("limited brands ltd")).to eq(limited)
      expect(Company.named("Acme Labs")).to be_nil
      expect(Company.named(" ")).to be_nil
    end

    it "never leaves only a leading The when it drops a legal suffix" do
      the_limited = Company.create!(name: "The Limited")

      expect(Company.named("the limited, inc.")).to eq(the_limited)
      expect(Company.named("The")).to be_nil
    end

    it "matches an Agency by the same rule, apart from Companies" do
      hunters = Agency.create!(name: "Hunters Recruitment Ltd")

      expect(Agency.named("hunters recruitment")).to eq(hunters)
      expect(Company.named("hunters recruitment")).to be_nil
    end
  end

  describe "#named_in?" do
    it "finds the name as whole words in text, by the same rule" do
      initech = Company.new(name: "Initech, Inc.")
      procter = Company.new(name: "Procter & Gamble")

      expect(initech.named_in?("Your application was sent to INITECH.")).to be(true)
      expect(initech.named_in?("Initechnology news")).to be(false)
      expect(procter.named_in?("A role at Procter and Gamble")).to be(true)
      expect(procter.named_in?("A role at P&G")).to be(false)
      expect(Company.new(name: "Procter and Gamble").named_in?("Procter & Gamble, Cincinnati")).to be(true)
    end

    it "never finds a name of only punctuation" do
      expect(Company.new(name: "—").named_in?("Interview — Tuesday")).to be(false)
    end
  end

  describe ".rebuild_keys!" do
    it "brings every stored key in line with the rule, for Companies and Agencies" do
      now = Time.current
      Company.insert_all!([ { name: "Acme L.L.C.", name_key: "acme l l c", created_at: now, updated_at: now } ])
      Agency.insert_all!([ { name: "Hunters & Co.", name_key: "hunters &", created_at: now, updated_at: now } ])

      OrganizationName.rebuild_keys!

      expect(Company.named("Acme")).to have_attributes(name: "Acme L.L.C.")
      expect(Agency.named("Hunters")).to have_attributes(name: "Hunters & Co.")
    end
  end
end
