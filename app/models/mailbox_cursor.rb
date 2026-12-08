# Where sync left off in one mailbox of an Inbox. A UID only means something within one
# UIDVALIDITY, so a changed UIDVALIDITY throws the cursor away (see InboxSync).
class MailboxCursor < ApplicationRecord
  belongs_to :inbox

  validates :mailbox, presence: true, uniqueness: { scope: :inbox_id }
  validates :uidvalidity, presence: true
  validates :last_uid, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  def valid_for?(uidvalidity)
    self.uidvalidity == uidvalidity
  end
end
