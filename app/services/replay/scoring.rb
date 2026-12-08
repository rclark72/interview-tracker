module Replay
  # Scores what extraction made against the owner's labels (spec section 13). After each interview
  # Email, the Opportunity it landed on is checked against the labelled company (case, punctuation
  # and "Inc"/"Ltd" ignored), Role (a close title match, as RoleTitle judges for Merge suggestions)
  # and Stage (exact). An Email that landed on nothing is wrong on every labelled field. Every
  # incoming interview Email of a labelled thread must land on the same Opportunity; the owner's
  # own messages get no extraction call, so they are left out.
  module Scoring
    FIELDS = %w[company role stage].freeze
    COMPANY_SUFFIXES = %w[inc ltd].freeze

    Check = Data.define(:outcome, :field, :expected, :got, :right) do
      def got_text = got || (outcome.landed.empty? ? "no Opportunity" : "blank")
    end

    LabelledThread = Data.define(:name, :landings) do
      def consistent? = landings.map(&:last).uniq.size == 1 && !landings.first.last.nil?
    end

    module_function

    def checks(outcome)
      sample = outcome.sample
      return [] unless sample.interview? && !outcome.sent

      landed = pick(outcome.landed, sample.company)
      FIELDS.filter_map do |field|
        expected = sample.public_send(field)
        next unless expected

        got = landed&.fetch(field.to_sym)
        Check.new(outcome:, field:, expected:, got:, right: !landed.nil? && same?(field, expected, got))
      end
    end

    def threads(outcomes)
      outcomes.select { _1.llm_classified? && _1.sample.labelled_thread }
              .group_by { _1.sample.labelled_thread }
              .select { |_, members| members.any? { _1.sample.interview? } }
              .map { |name, members| LabelledThread.new(name:, landings: members.map { [ _1, pick(_1.landed, _1.sample.company)&.fetch(:id) ] }) }
    end

    # An Email can land on several Opportunities; the one the labels describe is scored.
    def pick(landed, company)
      landed.find { company && same?("company", company, _1[:company]) } || landed.first
    end

    def same?(field, expected, got)
      case field
      when "company" then company_words(expected) == company_words(got)
      when "role" then RoleTitle.similar?(expected, got)
      else expected == got
      end
    end

    def company_words(name)
      name.to_s.downcase.scan(/[[:alnum:]&]+/) - COMPANY_SUFFIXES
    end
  end
end
