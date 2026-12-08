require "rails_helper"

RSpec.describe Extraction::Schema do
  def nodes(value)
    case value
    when Hash then [ value, *value.values.flat_map { nodes(_1) } ]
    when Array then value.flat_map { nodes(_1) }
    else []
    end
  end

  [ described_class::MAIN, described_class::SENT_MAIL ].each do |schema|
    it "never puts an enum beside a list of types in #{schema.fetch('name')}, which Anthropic rejects" do
      offenders = nodes(schema).select { _1.key?("enum") && _1["type"].is_a?(Array) }
      expect(offenders).to be_empty
    end
  end

  [ described_class::MAIN, described_class::SENT_MAIL ].each do |schema|
    it "keeps #{schema.fetch('name')} within Anthropic's limit on nullable and anyOf properties" do
      unions = nodes(schema).count { _1["type"].is_a?(Array) || _1.key?("anyOf") }
      expect(unions).to be <= described_class::UNION_LIMIT
    end
  end

  describe ".nullable_enum" do
    let(:schema) { { "schema" => described_class.nullable_enum(%w[full_time contract]).deep_stringify_keys } }

    it "accepts one of the values or null, and nothing else" do
      expect(described_class.errors("full_time", schema)).to be_empty
      expect(described_class.errors(nil, schema)).to be_empty
      expect(described_class.errors("part_time", schema)).not_to be_empty
    end
  end
end
