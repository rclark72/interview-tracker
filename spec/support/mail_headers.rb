# Header text for a message in a FakeImap mailbox.
module MailHeaderHelpers
  def mail_header(message_id:, from: "jo@acme.example", to: "owner@home.example", subject: "Hello",
                  date: "Tue, 1 Dec 2026 10:00:00 +0000", **extra)
    fields = { "From" => from, "To" => to, "Subject" => subject, "Date" => date, "Message-ID" => message_id }
    extra.each { |name, value| fields[name.to_s.split("_").map(&:capitalize).join("-")] = value }
    fields.compact.map { |name, value| "#{name}: #{value}\r\n" }.join + "\r\n"
  end
end

RSpec.configure { |config| config.include MailHeaderHelpers }
