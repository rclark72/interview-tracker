# frozen_string_literal: true

module SampleFetcher
  # A rough first guess at the `kind` column, from sender and subject only.
  # It only decides which messages are worth showing in candidates.csv and
  # pre-fills a label you then correct. It is not the prefilter design.
  module Guess
    ATS = /greenhouse|lever\.co|ashbyhq|myworkday|workday|smartrecruiters|jobvite|icims|bamboohr|recruitee|workable|teamtailor|rippling|gem\.com/
    SCHEDULERS = /calendly|goodtime|modernloop|cal\.com|prelude|zoom\.us/
    JOB_BOARDS = /linkedin|indeed|wellfound|angel\.co|glassdoor|ziprecruiter|dice\.com|hired\.com|otta|welcometothejungle|builtin|ycombinator|hn\.algolia/

    RULES = [
      [:rejection, /unfortunately|not (to )?(move|moving) forward|other candidates|decided to (pursue|proceed)|position has been filled|not be progressing/i],
      [:offer, /\boffer\b|compensation|references?\b/i],
      [:scheduling, /schedul|availability|invitation:|calendar|interview (confirm|invite|request)|reschedul|time to (chat|talk|connect)/i],
      [:ats_notice, /thank(s| you) for (applying|your (application|interest))|application (received|submitted|update)|we received your application/i],
      [:job_alert, /job alert|jobs? (for you|you may|matching)|new jobs|recommended jobs|is hiring|apply now/i],
      [:outreach, /recruit|opportunit|role|position|interview|hiring|talent|engineer|your background|quick chat|reach(ing)? out/i]
    ].freeze

    module_function

    # Returns a kind String, or nil if the message looks unrelated.
    def kind(from:, subject:)
      domain = Header.sender_domain(from)
      text = "#{subject} #{from}"
      rule = RULES.find { |_, re| text.match?(re) }&.first

      if domain.match?(JOB_BOARDS)
        return "job_alert" if rule.nil? || rule == :job_alert || rule == :outreach && from !~ /inmail|messaging/i
      end
      return "scheduling" if domain.match?(SCHEDULERS)
      return (rule || :ats_notice).to_s if domain.match?(ATS)

      rule&.to_s
    end

    INTERVIEW_KINDS = %w[outreach scheduling ats_notice rejection offer].freeze

    def label(kind)
      INTERVIEW_KINDS.include?(kind) ? "interview" : "lookalike"
    end
  end
end
