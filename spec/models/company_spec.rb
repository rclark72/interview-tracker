require "rails_helper"

RSpec.describe Company do
  it "has several email domains and is found by any of them" do
    company = Company.new(name: "Acme")
    company.add_domain("acme.example")
    company.add_domain("@Acme-Corp.Example")
    company.save!

    expect(company.domain_names).to contain_exactly("acme.example", "acme-corp.example")
    expect(Company.for_domain("ACME-corp.example")).to eq(company)
  end

  it "never takes an applicant tracking or scheduling host as its domain" do
    company = Company.new(name: "Acme")
    company.add_domain("greenhouse.io")
    company.add_domain("us.greenhouse-mail.io")

    expect(company).not_to be_valid
    expect(company.domains.flat_map { |domain| domain.errors[:domain] })
      .to all(eq("is an applicant tracking or scheduling host"))
  end

  it "never takes a personal mail domain" do
    company = Company.new(name: "Acme")
    company.add_domain("gmail.com")

    expect(company).not_to be_valid
    expect(company.domains.first.errors[:domain]).to eq([ "is a personal mail domain" ])
  end

  it "does not share a domain with another Company or an Agency" do
    Company.new(name: "Acme").tap { |company| company.add_domain("acme.example") }.save!
    agency = Agency.new(name: "Placers")
    agency.add_domain("acme.example")

    expect(agency).not_to be_valid
  end

  describe ".named" do
    it "finds a Company by name with case, punctuation and trailing legal suffixes aside (ADR 0004)" do
      acme = Company.create!(name: "Acme")
      bosch = Company.create!(name: "Robert Bosch GmbH")
      hp = Company.create!(name: "Hewlett-Packard Co., Ltd.")

      expect([ "Acme, Inc.", "ACME Inc", " acme. ", "Acme LLC" ].map { Company.named(_1) }).to all(eq(acme))
      expect(Company.named("robert bosch")).to eq(bosch)
      expect(Company.named("Hewlett Packard")).to eq(hp)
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

    it "matches an Agency by the same rule, apart from Companies" do
      hunters = Agency.create!(name: "Hunters Recruitment Ltd")

      expect(Agency.named("hunters recruitment")).to eq(hunters)
      expect(Company.named("hunters recruitment")).to be_nil
    end
  end
end
