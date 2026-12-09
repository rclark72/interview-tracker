# The Conversations on an Opportunity's page: every one holding an Email related to it, in full,
# with the owner's sent replies and any message in it that relates elsewhere or nowhere. Newest
# Conversation first (by its latest message), and newest message first inside each.
class OpportunityConversations
  # A message in the Conversation, with what it is to this Opportunity.
  Message = Data.define(:email, :reading, :others) do
    # :related to this Opportunity, :sent by the owner, :lookalike, :elsewhere (only other
    # Opportunities), :filtered, or :unchecked (not checked yet, or checked and related to none).
    def relation(opportunity)
      ids = email.opportunities.map { _1.kept_opportunity.id }
      return :related if ids.include?(opportunity.id)
      return :sent if email.sent?
      return :filtered if email.filtered?
      return :lookalike if email.lookalike?
      return :elsewhere if others.any?

      :unchecked
    end
  end

  Conversation = Data.define(:messages, :others) do
    def latest = messages.first
    def subject = messages.last.email.subject
    def key = messages.last.email.thread_key
    def size = messages.size
  end

  def initialize(opportunity)
    @opportunity = opportunity
  end

  def conversations
    @conversations ||= build
  end

  private

  def build
    keys = @opportunity.emails.distinct.pluck(:inbox_id, :thread_key)
    return [] if keys.empty?

    emails = keys.map { |inbox_id, thread_key| Email.where(inbox_id:, thread_key:) }.reduce(:or)
                 .includes(:inbox, opportunities: :merged_into).order(sent_at: :desc, id: :desc).to_a

    emails.group_by { [ _1.inbox_id, _1.thread_key ] }.values.map do |thread|
      messages = thread.map { |email| Message.new(email:, reading: EmailReading.new(email), others: others(email)) }
      Conversation.new(messages:, others: messages.flat_map(&:others).uniq)
    end.sort_by { -_1.latest.email.sent_at.to_f }
  end

  # The other Opportunities an Email relates to, as they stand after any hand merge.
  def others(email)
    email.opportunities.map(&:kept_opportunity).uniq.reject { _1.id == @opportunity.id }
  end
end
