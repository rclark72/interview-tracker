module Replay
  # Scores what extraction made against the owner's labels (spec section 13). After each incoming
  # interview Email, the Opportunity it landed on is checked against the labelled company (case,
  # punctuation and "Inc"/"Ltd" ignored), Role (a close title match, as RoleTitle judges for Merge
  # suggestions) and Stage (exact). An Email that landed on nothing is wrong on every labelled field.
  #
  # Every message of a labelled thread that the LLM classified must land on the same Opportunity.
  # The owner's own messages get no extraction call and the Prefilter's stops get none either, so
  # they are left out; so are threads with no interview Email, which have no Opportunity to land on.
  module Scoring
    COMPANY_SUFFIXES = %w[inc ltd].freeze

    # Whether a labelled field matches what extraction made, by field.
    SAME = {
      "company" => ->(expected, got) { Scoring.company_words(expected) == Scoring.company_words(got) },
      "role" => ->(expected, got) { RoleTitle.similar?(expected, got) },
      "stage" => ->(expected, got) { expected == got }
    }.freeze
    FIELDS = SAME.keys.freeze

    Check = Data.define(:outcome, :field, :expected, :got, :right) do
      def got_text = got || (outcome.landed.empty? ? "no Opportunity" : "blank")
    end

    LabelledThread = Data.define(:name, :landings) do
      def consistent? = landings.map(&:last).uniq.size == 1 && !landings.first.last.nil?
    end

    module_function

    def checks(outcome)
      sample = outcome.sample
      return [] unless outcome.incoming_interview?

      landed = pick(outcome.landed, sample.company)
      FIELDS.filter_map do |field|
        expected = sample.public_send(field)
        next unless expected

        got = landed&.public_send(field)
        Check.new(outcome:, field:, expected:, got:, right: !landed.nil? && SAME.fetch(field).call(expected, got))
      end
    end

    def threads(outcomes)
      outcomes.select { _1.llm_classified? && _1.sample.labelled_thread }
              .group_by { _1.sample.labelled_thread }
              .select { |_, members| members.any? { _1.sample.interview? } }
              .map do |name, members|
                LabelledThread.new(name:, landings: members.map { [ _1, pick(_1.landed, _1.sample.company)&.id ] })
              end
    end

    # An Email can land on several Opportunities; the one the labels describe is scored.
    def pick(landed, company)
      landed.find { company && SAME["company"].call(company, _1.company) } || landed.first
    end

    def company_words(name)
      name.to_s.downcase.scan(/[[:alnum:]&]+/) - COMPANY_SUFFIXES
    end
  end
end
