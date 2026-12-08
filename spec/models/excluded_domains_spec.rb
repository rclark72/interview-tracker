require "rails_helper"

RSpec.describe ExcludedDomains do
  it "names why a domain is excluded, matching subdomains" do
    expect(ExcludedDomains.reason_for("lever.co")).to eq(:ats)
    expect(ExcludedDomains.reason_for("hire.lever.co")).to eq(:ats)
    expect(ExcludedDomains.reason_for("Outlook.com")).to eq(:personal)
  end

  it "does not match a domain that only ends with the same letters" do
    expect(ExcludedDomains.reason_for("clever.co")).to be_nil
    expect(ExcludedDomains.reason_for("acme.example")).to be_nil
  end

  it "reads the list files, ignoring comments and blank lines" do
    expect(ExcludedDomains.lists[:ats]).to include("greenhouse.io", "calendly.com")
    expect(ExcludedDomains.lists.values.flatten).to all(match(/\A[a-z0-9.-]+\z/))
  end
end
