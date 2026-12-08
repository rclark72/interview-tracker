module Replay
  # Makes the LLM calls of a replay for EmailProcessing, as ExtractionCall does in the app, and
  # keeps an AnswerRecord of each. An answer saved by an earlier run is given again when its
  # AnswerKey is unchanged, so re-scoring after a scoring or applying change costs nothing;
  # otherwise, or when fresh, the LLM is called.
  class Answers
    # A saved answer, given as if the LLM had just said it.
    Recorded = Data.define(:provider, :model, :saved) do
      def call(**) = saved.to_llm_answer(provider)
    end

    # The LLM itself. With no key saved a call fails, and is counted, rather than stopping the run.
    Live = Data.define(:llm) do
      def provider = llm.provider
      def model = llm.model

      def call(**)
        llm.call(**)
      rescue LlmClient::NotSetUp => error
        raise LlmClient::Failed.new("#{error.message}, and there is no saved answer to reuse", duration_ms: 0)
      end
    end

    def initialize(llm, saved:, fresh: false)
      @llm = llm
      @saved = fresh ? {} : saved
      @records = {}
    end

    def provider = @llm.provider
    def model = @llm.model

    def main(email)
      EmailPreparer.call(email) unless email.prepared_text?
      ask(email, AnswerKey.for(model, email.prepared_text)) { ExtractionCall.main(email, client: _1) }
    end

    def sent_mail(email, opportunity:, deadlines:)
      EmailPreparer.call(email) unless email.prepared_text?
      input = Extraction::Prompt.sent_mail_input(email, opportunity:, deadlines:)
      key = AnswerKey.for(model, email.prepared_text, sent_mail_input: input)
      ask(email, key) { ExtractionCall.sent_mail(email, opportunity:, deadlines:, client: _1) }
    end

    # The AnswerRecords of the calls made for one Email since last asked, in order. Taken, as each
    # set of samples numbers its Emails from 1 again.
    def take_records(email) = @records.delete(email.id) || []

    private

    def ask(email, key)
      saved = @saved[key]
      extraction = yield(saved ? Recorded.new(provider:, model:, saved:) : Live.new(@llm))
      (@records[email.id] ||= []) << AnswerRecord.from_extraction(extraction, key:, reused: !saved.nil?)
      extraction
    end
  end
end
