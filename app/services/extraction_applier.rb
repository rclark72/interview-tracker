# Turns an answered Extraction into changes to Opportunities, Contacts, Interviews and
# Follow-ups (release one spec, section 9). A stub until the applying slices land: it changes
# nothing, so the Email stays unprocessed and its stored answer waits to be applied.
class ExtractionApplier
  def self.call(extraction)
    raise ArgumentError, "Extraction #{extraction.id} has no answer to apply" unless extraction.answered?

    nil
  end
end
