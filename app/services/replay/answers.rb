module Replay
  # Makes the main extraction call for each Email of a replay. An answer saved by an earlier run is
  # given again when the model, prompt version and prepared text are unchanged (AnswerKey), so
  # re-scoring after a scoring or applying change costs nothing; otherwise, or when fresh, the LLM
  # is called.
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
    end

    def provider = @llm.provider
    def model = @llm.model

    # The Email must be prepared already: its prepared text is part of what an answer answers.
    def call(email)
      key = AnswerKey.for(model, email.prepared_text)
      saved = @saved[key]
      client = saved ? Recorded.new(provider:, model:, saved:) : Live.new(@llm)
      AnswerRecord.from_extraction(ExtractionCall.main(email, client:), key:, reused: !saved.nil?)
    end
  end
end
