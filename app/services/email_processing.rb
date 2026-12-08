# What happens to an Email once it is stored and has passed the Prefilter, and what happens as time
# passes (release one spec, sections 8 to 11). The jobs and Replay both go through here, so a
# replay runs the same steps, in the same order, as the app.
#
# process: an incoming Email gets the main extraction call and its answer applied; one of the
# owner's sent messages gets the narrow sent-mail call for each Opportunity it may close Deadlines
# on (SentMailDeadlines). Then the Follow-up rules run, so a new Reply owed meets a reply already
# sent. An Email that is not waiting is left alone. The Opportunities it landed on have their
# duplicate Interviews folded (InterviewDuplicates).
#
# tick: scheduled Interviews whose time has passed become done, then the Follow-up rules, then the
# Quiet period. Both Interviews and the Quiet period are only known up to the oldest incoming
# Email still waiting, as that Email may move the Interview or restart the Quiet period.
#
# calls makes the LLM calls and stores them as Extractions: ExtractionCall in the app, the
# recorded or live answers in Replay. Waiting means no answer yet from calls' model and the
# current prompt, and fewer than MAX_FAILURES failed calls. A call that failed because of the LLM
# key doesn't count: the Email waits until the key is fixed.
class EmailProcessing
  MAX_FAILURES = 3

  # What processing one Email did: its Extractions, and the Opportunities its main answer landed on.
  Processed = Data.define(:extractions, :landed) do
    def self.nothing = new(extractions: [], landed: [])
  end

  # Whether Emails are extracted now: never while the Demo runs (onboarding spec, section 8), and
  # only while the LLM key in use allows it (LlmKey). Until then Emails wait.
  def self.runs?(setting = Setting.current)
    Demo.allows?(:extraction, setting) && LlmKey.in_use(setting).allows?(:extraction)
  end

  # Whether any of the given incoming Emails is still waiting, as the Backfill banner asks.
  def self.any_waiting_among?(emails) = new.any_waiting_among?(emails)

  def initialize(calls: ExtractionCall.new)
    @calls = calls
  end

  # Every Email waiting, incoming or sent, oldest first.
  def waiting
    sent = SentMailDeadlines.pending(model: @calls.model).map(&:first)
    (waiting_incoming.order(:sent_at).to_a + sent).uniq.sort_by { [ _1.sent_at, _1.id ] }
  end

  # When the oldest incoming Email still waiting was sent, or nil.
  def oldest_waiting_at
    waiting_incoming.minimum(:sent_at)
  end

  def any_waiting_among?(emails) = waiting_incoming.exists?(id: emails.select(:id))

  def process(email, now: Time.current)
    processed = email.sent? ? process_sent(email) : process_incoming(email)
    processed.landed.each { InterviewDuplicates.collapse!(_1) }
    FollowUpSweep.call(now:) unless processed.extractions.empty?
    processed
  end

  def tick(now: Time.current)
    read_up_to = [ now, oldest_waiting_at ].compact.min
    Interview.finish_past!(now: read_up_to)
    FollowUpSweep.call(now:)
    StageChanges.sweep_quiet_periods!(now: read_up_to)
  end

  private

  def waiting_incoming
    current = Extraction.main.where(model: @calls.model, prompt_version: Extraction::Prompt::VERSION)
    gave_up = current.counted_failures.group(:email_id).having("COUNT(*) >= ?", MAX_FAILURES).select(:email_id)

    Email.incoming.unprocessed.where.not(raw_source: nil)
         .where.not(id: current.answered.select(:email_id))
         .where.not(id: gave_up)
  end

  def process_incoming(email)
    return Processed.nothing unless waiting_incoming.exists?(email.id)

    extraction = @calls.main(email)
    landed = extraction.answered? ? ExtractionApplier.call(extraction) : []
    Processed.new(extractions: [ extraction ], landed:)
  end

  def process_sent(email)
    extractions = SentMailDeadlines.pending(Email.where(id: email.id), model: @calls.model).filter_map do |_, opportunity|
      SentMailDeadlines.check(email, opportunity, calls: @calls)
    end
    Processed.new(extractions:, landed: [])
  end
end
