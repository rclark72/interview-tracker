require "json_schemer"

class Extraction
  # The extraction contract (release one spec, section 8) as JSON Schema, given to the LLM as its
  # structured output and checked again on every answer. Every property is required and nullable
  # ones say so, which is what strict structured output on every provider asks for. Confidence is
  # always high, medium or low, never a number. Ids are strings: a candidate's id, or "new".
  #
  # Anthropic allows at most UNION_LIMIT properties that are nullable or anyOf in one schema, so
  # the Role's free-text fields are plain strings, empty when the email doesn't say.
  module Schema
    UNION_LIMIT = 16

    CONFIDENCE = { type: "string", enum: %w[high medium low] }.freeze

    def self.object(properties)
      { type: "object", properties:, required: properties.keys.map(&:to_s), additionalProperties: false }
    end

    def self.nullable(type) = { type: [ type, "null" ] }

    # Anthropic rejects an enum beside a list of types ("Enum value 'full_time' does not match
    # declared type"), so a nullable enum is a choice between the enum and null.
    def self.nullable_enum(values) = { anyOf: [ { type: "string", enum: values }, { type: "null" } ] }

    def self.array(items) = { type: "array", items: }

    def self.text_or_empty = { type: "string", description: "empty when not stated" }

    ORGANIZATION = object(name: nullable("string"), domain: nullable("string"))

    COMPLETED_FOLLOW_UP = object(
      id: { type: "string", description: "id of one of the open Deadlines given" },
      supporting_sentence: { type: "string" },
      confidence: CONFIDENCE
    )

    OPPORTUNITY = object(
      match: object(
        id: { type: "string", description: "a candidate Opportunity's id, or \"new\"" },
        confidence: CONFIDENCE
      ),
      company: ORGANIZATION,
      agency: ORGANIZATION,
      role: object(
        title: text_or_empty, level: text_or_empty, location: text_or_empty, remote: text_or_empty,
        employment_type: nullable_enum(Opportunity::EMPLOYMENT_TYPES.values),
        compensation: text_or_empty, posting_link: text_or_empty, other_details: text_or_empty
      ),
      stage_change: {
        anyOf: [
          object(stage: { type: "string", enum: Stage::ALL - [ Stage::GHOSTED ] },
                 supporting_sentence: { type: "string" }, confidence: CONFIDENCE),
          { type: "null" }
        ]
      },
      participants: array(object(
        name: nullable("string"), email: nullable("string"),
        part: { type: "string", enum: Participant::PARTS.values },
        works_for: nullable("string")
      )),
      interviews: array(object(
        id: { type: "string", description: "an open Interview's id, or \"new\"" },
        kind: { type: "string", enum: Interview::KINDS.values },
        status: { type: "string", enum: Interview::STATUSES.values },
        starts_at: { type: %w[string null], description: "ISO 8601 with its UTC offset" },
        time_zone: { type: %w[string null], description: "IANA zone name when known" },
        duration_minutes: nullable("integer"),
        reschedule_needed: { type: "boolean", description: "the email says its set time is off, and gives no new one" },
        people: array({ type: "string" }),
        confidence: CONFIDENCE
      )),
      follow_ups: array(object(
        kind: { type: "string", enum: %w[reply_owed deadline] },
        what: { type: "string" },
        due_on: { type: %w[string null], description: "YYYY-MM-DD" },
        supporting_sentence: { type: "string" },
        confidence: CONFIDENCE
      )),
      completed_follow_ups: array(COMPLETED_FOLLOW_UP)
    )

    MAIN = {
      name: "email_extraction",
      schema: object(relevant: { type: "boolean" }, reason: { type: "string" }, opportunities: array(OPPORTUNITY))
    }.deep_stringify_keys.freeze

    SENT_MAIL = {
      name: "sent_mail_extraction",
      schema: object(completed_follow_ups: array(COMPLETED_FOLLOW_UP))
    }.deep_stringify_keys.freeze

    # The ways an answer breaks the schema, as readable lines. Empty when it fits.
    def self.errors(answer, schema)
      JSONSchemer.schema(schema.fetch("schema")).validate(answer).map { |error| error.fetch("error") }
    end
  end
end
