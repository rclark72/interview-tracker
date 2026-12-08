module Replay
  # What a replayed answer answers. A saved answer is reused only when all of it is unchanged.
  # The sent-mail call also sees one Opportunity and its open Deadlines, so its key holds the SHA
  # of the whole input it was given; the main call's has none.
  AnswerKey = Data.define(:model, :prompt_version, :prepared_text_sha256, :sent_mail_input_sha256) do
    def self.for(model, prepared_text, sent_mail_input: nil)
      new(model:, prompt_version: Extraction::Prompt::VERSION,
          prepared_text_sha256: Digest::SHA256.hexdigest(prepared_text.to_s),
          sent_mail_input_sha256: sent_mail_input && Digest::SHA256.hexdigest(sent_mail_input))
    end
  end
end
