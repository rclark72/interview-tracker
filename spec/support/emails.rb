# Builds Emails for specs that don't care where on the server a message sits.
module EmailSpecHelpers
  def spec_inbox
    Inbox.find_or_create_by!(provider: :fastmail, address: "owner@home.example")
  end

  def email_attributes(message_id: "<#{SecureRandom.uuid}@spec.example>", **attributes)
    @spec_uid = (@spec_uid || 0) + 1
    { inbox: spec_inbox, mailbox: "INBOX", uidvalidity: 1, uid: @spec_uid, thread_key: message_id,
      message_id:, from_address: "jo@acme.example", sent_at: Time.current, direction: :incoming }.merge(attributes)
  end
end

RSpec.configure { |config| config.include EmailSpecHelpers }
