class Extraction
  # The words the LLM is given. Bump VERSION whenever the instructions or the layout of the input
  # change, so stored answers say which prompt produced them and replay re-runs what it affects.
  module Prompt
    VERSION = 5

    MAIN_INSTRUCTIONS = <<~TEXT.freeze
      You read one email from the owner's inbox for a personal job-search tracker. Decide whether it
      is about the owner's own job search, and if so, what it says about each job opening
      ("Opportunity") it concerns. Answer only from what the email, its thread summary and the
      calendar invites say. Never guess a value that isn't stated: use null, or an empty string
      for the role's text fields.

      Relevance
      - relevant is true only for mail about the owner's own candidacy: a recruiter or company
        writing to the owner personally, application updates, scheduling, interviews, offers,
        rejections. Job alerts, newsletters and mass mailshots that merely look similar are not
        relevant. Give a short reason either way. When relevant is false, opportunities is empty.

      Matching
      - Each candidate Opportunity is listed with its id. Set match.id to the candidate the email is
        about, or "new" when it is about none of them. With no candidates, only "new" is possible.
      - An email that names several openings written to the owner personally gives one entry per
        opening.
      - Company is the employer with the opening; agency is a recruiting agency acting for it. Give
        each one's name and its own email domain, never the domain of an applicant tracking system,
        a scheduling tool or a personal mail provider. When an agency doesn't name its client,
        company is null and any hint about the client goes in role.other_details.

      Stages: prospect, applied, screening, interviewing, offer, rejected, withdrawn
      - prospect: a recruiter or company reaches out, or the owner is considering applying.
      - applied: the owner applied, or was submitted for the role.
      - screening: a first call with a recruiter or talent partner, often called a recruiter screen,
        phone screen or intro call, however the invite words it ("interview request", "please
        interview with").
      - interviewing: rounds after the screen with the hiring team: hiring manager, technical,
        take-home review, panel or onsite.
      - offer: an offer is made. rejected: the company declines the owner. withdrawn: the owner
        pulls out.
      - stage_change is set only when the email says the Opportunity moved, with the sentence that
        says so. Otherwise it is null. Scheduling a recruiter or phone screen is screening, never
        interviewing.

      People: give each person's name, address when known, part (recruiter, hiring_manager or
      interviewer) and the company or agency they work for.

      Interviews
      - Use an open Interview's id when the email is about it (a reschedule moves the same one),
        else "new". An open Interview's earlier times are times it was moved from: an email naming
        one of them is about that Interview. With no firm time the status is proposed and starts_at
        is null. Calendar invites, read by code, are listed separately: trust their times.
      - reschedule_needed is true only when the email says the Interview's set time no longer
        works and gives no new firm time, such as "something came up, can we find another time?".
        Otherwise false.
      - starts_at is ISO 8601 with its UTC offset, as stated in the email.
      - kind is phone_screen for the first screen with a recruiter or talent partner, whatever form
        it takes: a call, a video call, or a recorded or AI-platform interview. An Interview a
        recruiter invites the owner to with no one from the hiring team named is a phone_screen.

      Follow-ups
      - reply_owed: the sender asks the owner for something by reply, such as sending times.
      - deadline: the owner must do something by a stated date, such as a take-home or a form.
        A deadline with no date is a reply_owed. due_on is YYYY-MM-DD or null.
      - completed_follow_ups lists the ids of open Deadlines this email says are done.

      Every confidence is high, medium or low.
    TEXT

    SENT_MAIL_INSTRUCTIONS = <<~TEXT.freeze
      You read one email the owner sent, for a personal job-search tracker. The owner has the open
      Deadlines listed below for one job opening. List the ids of the Deadlines this email shows the
      owner has now done, each with the sentence that shows it and a confidence of high, medium or
      low. If it shows none done, give an empty list.
    TEXT

    module_function

    def main_input(email, candidates:, invites:)
      [
        "Email:\n#{email.prepared_text}",
        invites_section(invites),
        candidates_section(candidates)
      ].join("\n\n")
    end

    def sent_mail_input(email, opportunity:, deadlines:)
      [
        "Email the owner sent:\n#{email.prepared_text}",
        "Opportunity: #{opportunity.display_name}#{" (#{opportunity.role_title})" if opportunity.role_title}",
        "Open Deadlines:\n#{deadline_lines(deadlines)}"
      ].join("\n\n")
    end

    def invites_section(invites)
      return "Calendar invites: none" if invites.empty?

      lines = invites.map do |invite|
        people = invite.attendees.map { |person| person_text(person) }.join(", ")
        [
          "- UID #{invite.uid}, #{invite.cancellation? ? 'CANCELLED' : invite.method}, sequence #{invite.sequence}",
          ("  summary: #{invite.summary}" if invite.summary),
          ("  starts: #{invite.local_starts_at.iso8601}#{" (#{invite.time_zone})" if invite.time_zone}" if invite.starts_at),
          ("  duration: #{invite.duration_minutes} minutes" if invite.duration_minutes),
          ("  organizer: #{person_text(invite.organizer)}" if invite.organizer),
          ("  attendees: #{people}" if people.present?)
        ].compact
      end
      "Calendar invites (read by code):\n#{lines.flatten.join("\n")}"
    end

    def candidates_section(candidates)
      return "Candidate Opportunities: none, so match.id can only be \"new\"" if candidates.empty?

      "Candidate Opportunities:\n#{candidates.map { |opportunity| candidate_text(opportunity) }.join("\n\n")}"
    end

    def candidate_text(opportunity)
      deadlines = opportunity.open_deadlines
      role = {
        "title" => opportunity.role_title, "level" => opportunity.role_level,
        "location" => opportunity.role_location, "remote" => opportunity.role_remote,
        "employment type" => opportunity.role_employment_type, "compensation" => opportunity.role_compensation,
        "posting link" => opportunity.role_posting_url, "other details" => opportunity.role_other_details
      }.compact_blank
      interviews = opportunity.interviews.select { |interview| interview.proposed? || interview.scheduled? }
      [
        "- id #{opportunity.id}: stage #{opportunity.stage}",
        "  company: #{organization_text(opportunity.company)}",
        "  agency: #{organization_text(opportunity.agency)}",
        *role.map { |field, value| "  #{field}: #{value}" },
        "  open Interviews:#{interviews.empty? ? ' none' : ''}",
        *interviews.map { |interview| "    - #{interview_text(interview)}" },
        "  open Deadlines:#{deadlines.empty? ? ' none' : ''}",
        *(deadlines.empty? ? [] : deadline_lines(deadlines).lines.map { |line| "  #{line.chomp}" })
      ].join("\n")
    end

    def organization_text(organization)
      return "unknown" unless organization

      domains = organization.domain_names
      domains.empty? ? organization.name : "#{organization.name} (#{domains.join(', ')})"
    end

    def interview_text(interview)
      time = interview.starts_at ? interview.local_starts_at.iso8601 : "no time yet"
      earlier = interview.earlier_times.map { zoned(interview, _1).iso8601 }
      "id #{interview.id}: #{interview.kind}, #{interview.status}, #{time}" \
        "#{", #{interview.duration_minutes} minutes" if interview.duration_minutes}" \
        "#{", earlier times #{earlier.join(', ')}" if earlier.any?}"
    end

    def zoned(interview, time)
      interview.time_zone.present? ? time.in_time_zone(interview.time_zone) : time
    end

    def deadline_lines(deadlines)
      return "none" if deadlines.empty?

      deadlines.map { |deadline| "- id #{deadline.id}: #{deadline.what}, due #{deadline.due_on || 'no date'}" }.join("\n")
    end

    def person_text(person)
      person[:name] ? "#{person[:name]} <#{person[:address]}>" : person[:address]
    end
  end
end
