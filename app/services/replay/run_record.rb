module Replay
  # One saved run, as written to replay-runs/<id>.json: the model, prompt and preparer versions,
  # when it started and how long it took, and every sample's result with its answer.
  RunRecord = Data.define(:id, :model, :provider, :prompt_version, :preparer_version, :started_at, :duration_ms,
                          :emails) do
    def self.from_json(hash)
      emails = hash["emails"].to_a.map { RunRecord::Result.from_json(_1) }
      new(**members.index_with { hash[_1.to_s] }.merge(emails:))
    end

    def answers = emails.filter_map(&:answer)

    def as_json(*) = to_h.as_json
  end

  # One sample's line in a run: its result, compared between runs, and the answer it got, if any.
  # synthetic marks one of the committed made-up Emails; runs saved before them have it nil.
  RunRecord::Result = Data.define(:file, :label, :synthetic, :result, :cut, :answer) do
    def self.from_json(hash)
      answer = hash["answer"] && AnswerRecord.from_json(hash["answer"])
      new(**members.index_with { hash[_1.to_s] }.merge(answer:))
    end

    def as_json(*) = to_h.as_json
  end
end
