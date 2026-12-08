require "rails_helper"

RSpec.describe Imap::Session do
  it "logs in with the address, or with the login name an Other IMAP server is given" do
    yahoo = Inbox.create!(provider: :yahoo, address: "me@yahoo.example", app_password: "pw", login: "ignored")
    other = Inbox.create!(provider: :other, address: "me@work.example", app_password: "pw",
                          host: "Mail.Work.Example ", port: 143, security: "starttls", login: "me")
    other_by_address = Inbox.create!(provider: :other, address: "me2@work.example", app_password: "pw",
                                     host: "mail.work.example", port: 993)

    expect([ yahoo, other, other_by_address ].map(&:login_name)).to eq(%w[me@yahoo.example me me2@work.example])
    expect(other).to have_attributes(host: "mail.work.example", port: 143, starttls?: true)
    expect(other_by_address).to have_attributes(security: "tls", starttls?: false)
  end

  it "sends the login name to the server" do
    server = FakeImap.new
    allow(server).to receive(:login).and_call_original
    inbox = Inbox.create!(provider: :other, address: "me@work.example", app_password: "pw", host: "mail.work.example",
                          port: 993, login: "me")

    described_class.open(inbox, client: ->(*) { server }) { nil }

    expect(server).to have_received(:login).with("me", "pw")
  end

  it "connects to each provider's server, and to Proton's Bridge on this Mac over STARTTLS" do
    expect(Inbox.new(provider: :icloud)).to have_attributes(host: "imap.mail.me.com", port: 993, starttls?: false)
    expect(Inbox.new(provider: :proton)).to have_attributes(host: "127.0.0.1", port: 1143, starttls?: true,
                                                            self_signed_ok?: true)
    expect(Inbox.new(provider: :other, host: "127.0.0.1")).not_to be_self_signed_ok
  end

  it "runs STARTTLS before logging in, trusting a self-signed certificate only for Bridge" do
    plain = instance_double(Net::IMAP)
    allow(Net::IMAP).to receive(:new).and_return(plain)
    allow(plain).to receive(:starttls)

    described_class.connect(Inbox.new(provider: :proton))
    expect(plain).to have_received(:starttls).with(verify_mode: OpenSSL::SSL::VERIFY_NONE)

    described_class.connect(Inbox.new(provider: :other, host: "mail.work.example", port: 143, security: "starttls"))
    expect(plain).to have_received(:starttls).with(no_args)
    expect(Net::IMAP).to have_received(:new).with("mail.work.example", port: 143, open_timeout: 30)

    described_class.connect(Inbox.new(provider: :zoho))
    expect(Net::IMAP).to have_received(:new).with("imap.zoho.com", port: 993, ssl: true, open_timeout: 30)
  end

  it "closes the connection when STARTTLS fails" do
    plain = instance_double(Net::IMAP, disconnect: nil)
    allow(Net::IMAP).to receive(:new).and_return(plain)
    allow(plain).to receive(:starttls).and_raise(OpenSSL::SSL::SSLError)

    expect { described_class.connect(Inbox.new(provider: :proton)) }.to raise_error(OpenSSL::SSL::SSLError)
    expect(plain).to have_received(:disconnect)
  end
end
