require "rails_helper"

RSpec.describe Codespace do
  let(:codespace_env) do
    { "CODESPACES" => "true", "CODESPACE_NAME" => "fluffy-waddle", "GITHUB_CODESPACES_PORT_FORWARDING_DOMAIN" => "app.github.dev" }
  end

  it "gives the forwarded https address of a port in a codespace" do
    expect(described_class.url(3000, env: codespace_env)).to eq("https://fluffy-waddle-3000.app.github.dev")
    expect(described_class.domain(env: codespace_env)).to eq("app.github.dev")
  end

  it "gives nothing outside a codespace" do
    expect(described_class.url(3000, env: {})).to be_nil
    expect(described_class.domain(env: {})).to be_nil
    expect(described_class.url(3000, env: codespace_env.merge("CODESPACES" => "false"))).to be_nil
  end
end
