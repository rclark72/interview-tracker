require "rails_helper"
require "socket"

RSpec.describe DevServer do
  let(:port) { TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] } }
  let(:out) { StringIO.new }

  # The default address depends on whether the specs run in a codespace.
  before { allow(Codespace).to receive(:url).and_return(nil) }

  # Stands in for bin/dev: foreman's lines keep coming for a while after the
  # web server first answers.
  def fake_dev(port)
    [ RbConfig.ruby, "-rsocket", "-e", <<~RUBY ]
      $stdout.sync = true
      puts "web.1     | starting"
      sleep 0.3
      server = TCPServer.new("127.0.0.1", #{port})
      puts "web.1     | Listening on http://127.0.0.1:#{port}"
      sleep 0.3
      puts "sidekiq.1 | Sidekiq ready"
      sleep 2
    RUBY
  end

  it "prints the browser address once the web server answers and its startup output has settled" do
    status = described_class.new(command: fake_dev(port), port: port, out: out, settle: 0.6).run

    expect(status).to eq(0)
    expect(out.string.lines.map(&:chomp)).to eq([
      "web.1     | starting",
      "web.1     | Listening on http://127.0.0.1:#{port}",
      "sidekiq.1 | Sidekiq ready",
      "",
      "Open http://localhost:#{port} to set up your tracker."
    ])
  end

  it "prints the codespace's forwarded address when there is one" do
    allow(Codespace).to receive(:url).with(port).and_return("https://fluffy-3000.app.github.dev")
    described_class.new(command: fake_dev(port), port: port, out: out, settle: 0.6).run

    expect(out.string.lines.last).to eq("Open https://fluffy-3000.app.github.dev to set up your tracker.\n")
  end

  it "passes on the server's failure without an address" do
    status = described_class.new(command: [ RbConfig.ruby, "-e", "puts 'boom'; exit 3" ], port: port, out: out).run

    expect(status).to eq(3)
    expect(out.string).to eq("boom\n")
  end
end
