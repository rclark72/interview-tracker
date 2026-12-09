# Decides which Interviewer briefs are written, and queues them (docs/contact-profiles-spec.md
# section 7). Every trigger asks it to write some Contact profile's briefs on some Interviews, and
# it writes only:
# - on proposed or scheduled Interviews: done and cancelled ones keep theirs as they were;
# - from a Contact profile that is in, once its web findings have landed: while they are being
#   looked up nothing is written, and LookUpWebFindingsJob writes them when they land, so each
#   brief is written once;
# - outside the Demo, whose briefs are written in advance (section 11).
# A brief written again says "Writing the brief" over what it said before (WriteInterviewerBriefJob,
# which checks the LLM key and the Demo again when it runs).
#
# The triggers: the Contact profile arriving or looked up again (after its web findings), the
# Contact put on an Interview, a Contact merge or an Interview fold undone (section 8), the Owner
# profile arriving or cleared, the LLM key catching up, and Rewrite.
module InterviewerBriefs
  class << self
    # Writes profile's briefs on interviews, new or again: by default on every Interview its Contact
    # is on. Returns the briefs queued.
    def write_later(profile, on: profile.contact.interviews)
      return [] unless writes_from?(profile)

      Array(on).select(&:open?).map do |interview|
        queue(InterviewerBrief.find_or_create_by!(interview:, contact_profile: profile))
      end
    end

    # contact was put on interview (InterviewContact). Only an Interview fold puts a Contact on an
    # Interview that already holds their brief, brought along from the Interview folded away
    # (section 8: the kept Interview "takes the other's" brief): it is left as it is, unless it had
    # failed. No Contact is taken off an Interview and put back, so no brief is kept from before.
    def put_on(interview, contact)
      profile = ContactProfile.find_by(contact:) or return []
      existing = profile.briefs.find_by(interview:)
      return [] if existing && !existing.failed?

      write_later(profile, on: interview)
    end

    # The Owner profile arrived, was looked up again or was cleared: every brief on a proposed or
    # scheduled Interview is written again, with the common ground it gives or without it.
    def rewrite_all_later
      InterviewerBrief.on_open_interviews.includes(:interview, :contact_profile).find_each do |brief|
        write_later(brief.contact_profile, on: brief.interview)
      end
    end

    # The LLM key in use works again (LlmKeyCatchUpJob): the briefs that waited for it are written.
    # One that waited on an Interview since done or cancelled is not: deleted if it was never
    # written, and otherwise left saying what it said before. Those whose web findings were just
    # queued again wait for them.
    def catch_up
      return unless Demo.allows?(:write_briefs)

      waiting = InterviewerBrief.waiting_for_key
      closed = waiting.where.not(interview: Interview.open_status)
      closed.where(content: nil).delete_all
      closed.update_all(status: "written")
      waiting.includes(:interview, :contact_profile).find_each do |brief|
        write_later(brief.contact_profile, on: brief.interview)
      end
    end

    private

    def writes_from?(profile)
      Demo.allows?(:write_briefs) && profile.shows_facts? && !profile.web_findings_looking_up?
    end

    def queue(brief)
      brief.update!(status: :writing)
      WriteInterviewerBriefJob.perform_later(brief)
      brief
    end
  end
end
