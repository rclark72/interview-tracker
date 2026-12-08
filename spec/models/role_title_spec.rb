require "rails_helper"

RSpec.describe RoleTitle do
  it "finds titles similar when they name the same opening" do
    expect(described_class).to be_similar("Senior Software Engineer", "Sr. Software Engineer")
    expect(described_class).to be_similar("SWE", "Software Engineer")
    expect(described_class).to be_similar("Software Engineer", "Senior Software Engineer, Backend")
    expect(described_class).to be_similar("Staff Engineer - Platform", "Staff Engineer, Platform Team")
  end

  it "finds titles different when they name different openings" do
    expect(described_class).not_to be_similar("Senior Engineer", "Staff Engineer")
    expect(described_class).not_to be_similar("Software Engineer", "Engineering Manager")
    expect(described_class).not_to be_similar("Senior Engineer, Payments", "Senior Engineer, Search")
  end

  it "finds titles the same only when their words are, abbreviations spelled out" do
    expect(described_class).to be_same("Sr. SWE", "Senior Software Engineer")
    expect(described_class).to be_same("Staff Engineer - Platform", "staff engineer, platform")
    expect(described_class).not_to be_same("Software Engineer", "Senior Software Engineer")
    expect(described_class).not_to be_same(nil, "")
  end

  it "never finds a blank title similar" do
    expect(described_class).not_to be_similar(nil, "Software Engineer")
    expect(described_class).not_to be_similar("", "")
  end
end
