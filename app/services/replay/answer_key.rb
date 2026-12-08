module Replay
  # What a replayed answer answers. A saved answer is reused only when all three are unchanged.
  AnswerKey = Data.define(:model, :prompt_version, :prepared_text_sha256) do
    def self.for(model, prepared_text)
      new(model:, prompt_version: Extraction::Prompt::VERSION,
          prepared_text_sha256: Digest::SHA256.hexdigest(prepared_text.to_s))
    end
  end
end
