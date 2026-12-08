module Replay
  # Stands in for the LlmClient during a replay. An answer saved by an earlier run is reused when
  # the model, prompt version and prepared text are unchanged, so re-scoring after a scoring or
  # applying change costs nothing; otherwise, or when fresh, the LLM is called. Only answers that
  # came back are saved for reuse: a failed call is tried again next run.
  class Answers
    def self.key(model, prompt_version, prepared_text_sha256) = [ model, prompt_version.to_i, prepared_text_sha256 ].join("/")

    def self.digest(prepared_text) = Digest::SHA256.hexdigest(prepared_text.to_s)

    attr_reader :reused

    def initialize(llm, saved:, fresh: false)
      @llm = llm
      @saved = fresh ? {} : saved
    end

    def provider = @llm.provider
    def model = @llm.model

    # Says which Email the next call is about. Its prepared text is part of what an answer answers.
    def for(email)
      @digest = self.class.digest(email.prepared_text)
      @reused = false
      self
    end

    def digest = @digest

    def call(instructions:, input:, schema:)
      saved = @saved[self.class.key(model, Extraction::Prompt::VERSION, @digest)]
      return reuse(saved) if saved

      @llm.call(instructions:, input:, schema:)
    rescue LlmClient::NotSetUp => error
      raise LlmClient::Failed.new("#{error.message}, and there is no saved answer to reuse", duration_ms: 0)
    end

    private

    def reuse(saved)
      @reused = true
      parsed = begin
        JSON.parse(saved["raw_answer"])
      rescue JSON::ParserError
        nil
      end
      LlmClient::Answer.new(provider:, model:, content: saved["raw_answer"], parsed:,
                            input_tokens: saved["input_tokens"], output_tokens: saved["output_tokens"],
                            duration_ms: saved["duration_ms"])
    end
  end
end
