# Runs one LLM call about one Email and stores it as an Extraction, answered or failed, so nothing
# is lost and every call can be replayed or costed (release one spec, section 8).
#
# main: for an incoming Email that passed the prefilter. Its input is the prepared Email with its
# thread summary, code's reading of its calendar invites, and each candidate Opportunity with its
# fields, open Interviews and open Deadlines.
#
# sent_mail: the narrow call for one of the owner's sent messages while an Opportunity it relates
# to has open Deadlines. It is told the message is the owner's own, sees only that Opportunity's
# open Deadlines, and can only report which of them are done.
class ExtractionCall
  # An Opportunity's open Deadlines, as the LLM sees them.
  OPEN_DEADLINES = lambda do |opportunity|
    opportunity.follow_ups.open.deadline.order(:due_on, :id)
               .map { Extraction::Prompt::Deadline.new(id: _1.id, what: _1.what, due_on: _1.due_on) }
  end

  def self.main(email, **options)
    new(**options).main(email)
  end

  def self.sent_mail(email, opportunity:, deadlines:, **options)
    new(**options).sent_mail(email, opportunity:, deadlines:)
  end

  def initialize(client: LlmClient.new, deadlines: OPEN_DEADLINES)
    @client = client
    @deadlines = deadlines
  end

  def main(email)
    raise ArgumentError, "Email #{email.id} is the owner's own; use the sent-mail call" if email.sent?

    prepare(email)
    candidates = Extraction::Candidates.for(email)
    opportunities = Opportunity.where(id: candidates.ids).includes(:interviews, company: :domains, agency: :domains).order(:id)
    input = Extraction::Prompt.main_input(email, candidates: opportunities, invites: CalendarInvite.read(email.raw_source),
                                                 deadlines: @deadlines)
    run(email, kind: :main, input:, instructions: Extraction::Prompt::MAIN_INSTRUCTIONS, schema: Extraction::Schema::MAIN,
               candidate_ids: candidates.ids, candidate_source: candidates.source) do |answer|
      contract_errors(answer, opportunities)
    end
  end

  def sent_mail(email, opportunity:, deadlines:)
    raise ArgumentError, "Email #{email.id} is incoming; use the main call" unless email.sent?
    raise ArgumentError, "the sent-mail call needs open Deadlines" if deadlines.empty?

    prepare(email)
    input = Extraction::Prompt.sent_mail_input(email, opportunity:, deadlines:)
    run(email, kind: :sent_mail, input:, opportunity:, instructions: Extraction::Prompt::SENT_MAIL_INSTRUCTIONS,
               schema: Extraction::Schema::SENT_MAIL, candidate_ids: [ opportunity.id ]) do |answer|
      unknown_deadlines(answer, deadlines)
    end
  end

  private

  def prepare(email)
    EmailPreparer.call(email) unless email.prepared_text? && email.preparer_version == EmailPreparer::VERSION
  end

  def run(email, kind:, input:, instructions:, schema:, candidate_ids:, candidate_source: nil, opportunity: nil)
    extraction = Extraction.new(email:, kind:, input:, candidate_ids:, candidate_source:, opportunity:,
                                provider: @client.provider, model: @client.model,
                                prompt_version: Extraction::Prompt::VERSION, preparer_version: email.preparer_version)
    begin
      answer = @client.call(instructions:, input:, schema:)
      extraction.assign_attributes(raw_answer: answer.content, input_tokens: answer.input_tokens,
                                   output_tokens: answer.output_tokens, duration_ms: answer.duration_ms)
      errors = answer.parsed.nil? ? [ "the answer is not JSON" ] : Extraction::Schema.errors(answer.parsed, schema)
      errors = yield(answer.parsed) if errors.empty?
      errors.empty? ? extraction.answer = answer.parsed : extraction.error = errors.join("\n")
    rescue LlmClient::Failed => failure
      extraction.assign_attributes(error: failure.message, duration_ms: failure.duration_ms)
    end
    extraction.tap(&:save!)
  end

  # What the schema can't say: matches name a candidate or "new", Interview ids are open ones on
  # that candidate, completed Deadlines are ones that were given.
  def contract_errors(answer, opportunities)
    by_id = opportunities.index_by { |opportunity| opportunity.id.to_s }
    answer["opportunities"].each_with_index.flat_map do |entry, index|
      match = entry.dig("match", "id")
      next [ "opportunities[#{index}] matches #{match}, which is not a candidate" ] unless match == "new" || by_id.key?(match)

      opportunity = by_id[match]
      open_interviews = opportunity ? opportunity.interviews.select { _1.proposed? || _1.scheduled? }.map { _1.id.to_s } : []
      deadline_ids = opportunity ? @deadlines.call(opportunity).map { _1.id.to_s } : []
      bad_interviews = entry["interviews"].map { _1["id"] } - [ "new", *open_interviews ]
      bad_deadlines = entry["completed_follow_ups"].map { _1["id"] } - deadline_ids
      [
        *bad_interviews.map { "opportunities[#{index}] names Interview #{_1}, which is not open on it" },
        *bad_deadlines.map { "opportunities[#{index}] completes Deadline #{_1}, which is not open on it" }
      ]
    end
  end

  def unknown_deadlines(answer, deadlines)
    unknown = answer["completed_follow_ups"].map { _1["id"] } - deadlines.map { _1.id.to_s }
    unknown.map { "completes Deadline #{_1}, which was not given" }
  end
end
