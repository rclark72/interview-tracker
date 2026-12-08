module Replay
  # One saved run, as written to replay-runs/<id>.json: the model, prompt and preparer versions,
  # when it started and how long it took, and every sample's result with its answer.
  RunRecord = Data.define(:id, :model, :provider, :prompt_version, :preparer_version, :started_at, :duration_ms,
                          :emails) do
    def self.from_json(hash)
      emails = hash["emails"].to_a.map { RunRecord::Result.from_json(_1) }
      new(**members.index_with { hash[_1.to_s] }.merge(emails:))
    end

    def answers = emails.flat_map { [ _1.answer, *_1.sent_mail_answers ] }.compact

    def as_json(*) = to_h.as_json
  end

  # One sample's line in a run: its result, compared between runs, and the answers it got: its main
  # call's, if any, and its sent-mail calls'. synthetic marks one of the committed made-up Emails;
  # runs saved before them have it nil.
  RunRecord::Result = Data.define(:file, :label, :synthetic, :result, :cut, :answer, :sent_mail_answers) do
    def self.from_json(hash)
      answer = hash["answer"] && AnswerRecord.from_json(hash["answer"])
      sent_mail_answers = hash["sent_mail_answers"].to_a.map { AnswerRecord.from_json(_1) }
      new(**members.index_with { hash[_1.to_s] }.merge(answer:, sent_mail_answers:))
    end

    def as_json(*) = to_h.as_json
  end
end
