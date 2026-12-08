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

  it "keeps the owner's notes" do
    expect(Company.create!(name: "Acme", notes: "Met at a meetup").notes).to eq("Met at a meetup")
  end
end
