# Searches LinkedIn for a Contact's Possible matches with Apify's search actor
# (docs/contact-profiles-spec.md sections 2 and 4), and keeps what it finds in place of the Possible
# matches the Contact had. An empty dataset is no one found, not an error. Raises
# ApifyClient::Failed, or Gone when the search was dropped while the actor ran: a name or Company
# change replaced it, and the answer is no longer about the right person.
class PossibleMatchSearch
  class Gone < StandardError; end

  def self.call(search, client: ApifyClient.new) = new(client).call(search)

  def initialize(client)
    @client = client
  end

  def call(search)
    asked = search.input
    records = @client.run(ApifyClient::SEARCH_ACTOR, asked)
    LinkedinSearch.transaction do
      current = LinkedinSearch.lock.find_by(id: search.id)
      raise Gone, "LinkedIn search #{search.id} was dropped or replaced while it ran" unless current&.searching? && current.input == asked

      current.found!(records)
    end
  end
end
