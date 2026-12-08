# Synthetic replay Emails

Eleven made-up Emails that every full `bin/rails replay` runs as well as the samples: replayed
from their own empty database, scored apart from the owner's samples, and reported under
"Synthetic Emails" (release one spec, section 13). They cover cases a real inbox may not hold yet:
blunt, vague and ATS rejections, an agency saying the role is filled without naming the Company,
an offer, a compensation call, a reference request, an application received, the owner withdrawing
and a job alert.

The owner withdrawing is modelled as the recruiter's reply confirming the withdrawal
(`withdrawal-acknowledged.eml`, after the invitation in `withdrawal-schedule.eml`), not as the
owner's own message: the owner's sent mail only gets the sent-mail call, which can close
Deadlines but not move a Stage, so a withdrawal written by the owner would never be extracted or
scored.

Everything here is fictional. Every person, company and address is made up and on a reserved
`.example` domain, except the ATS rejection, which comes from an applicant tracking host on
`config/lists/ats_hosts.txt` because that is what such mail looks like. The owner is always
`alex@candidate.example` (`Replay::SyntheticSamples::OWNER`), so the prepared text of each Email,
and with it the reuse of saved answers, is the same in every checkout.

`labels.csv` has the sample fetcher's columns. Replay shows these files as `synthetic/<file>`.
Real email never goes here. Changing an Email here means the recorded run in
`spec/fixtures/files/replay/replay-runs/` must be recorded again (see the README there).
