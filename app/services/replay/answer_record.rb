module Replay
  # One LLM call of a replay, as saved in the run's JSON: what it answered (AnswerKey), the raw
  # answer, tokens and time, whether it was reused from an earlier run, and its error if any.
  AnswerRecord = Data.define(:model, :prompt_version, :prepared_text_sha256, :sent_mail_input_sha256, :raw_answer,
                             :input_tokens, :output_tokens, :duration_ms, :reused, :error) do
    def self.from_json(hash) = new(**members.index_with { hash[_1.to_s] })

    def self.from_extraction(extraction, key:, reused:)
      new(**key.to_h, raw_answer: extraction.raw_answer, input_tokens: extraction.input_tokens,
          output_tokens: extraction.output_tokens, duration_ms: extraction.duration_ms, reused:,
          error: extraction.error)
    end

    def key = AnswerKey.new(model:, prompt_version:, prepared_text_sha256:, sent_mail_input_sha256:)

    def sent_mail? = !sent_mail_input_sha256.nil?

    # The call failed: no answer came back.
    def failed? = raw_answer.nil?

    # An answer came back and passed the schema and contract checks, so it was applied.
    def answered? = !failed? && error.nil?

    # Only answers that came back are reused: a failed call is tried again next run.
    def reusable? = !failed? && !prepared_text_sha256.nil?

    # USD, from a price per million tokens in and out.
    def cost(price)
      (input_tokens.to_i * price[:input] + output_tokens.to_i * price[:output]) / 1_000_000.0
    end

    # The saved answer as the LlmClient would have given it.
    def to_llm_answer(provider)
      parsed = begin
        JSON.parse(raw_answer)
      rescue JSON::ParserError
        nil
      end
      LlmClient::Answer.new(provider:, model:, content: raw_answer, parsed:, input_tokens:, output_tokens:, duration_ms:)
    end

    def as_json(*) = to_h.as_json
  end
end
