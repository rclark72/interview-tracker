# Interview tracker: release one spec

The build-ready spec for release one, assembled from every decision on
[Map: Interview tracker, release one](https://github.com/rclark72/interview-tracker/issues/8).
Each section links the ticket that holds the full reasoning. Domain terms are defined in
[GLOSSARY.md](../GLOSSARY.md) and are used here with those meanings. The domain term is
**Opportunity**, never Application.

## 1. What release one is

A single-user Rails app that runs on the owner's Mac. It reads the owner's Gmail and Fastmail
**Inboxes**, lets a cheap rules prefilter pick the **Emails** worth checking, sends those to a
low-cost hosted LLM that finds **Opportunities**, **Companies**, **Agencies**, **Contacts** and
**Interviews**, and shows the result in a tracker the owner corrects by hand.

- One user, no sign-up, no hosting. It runs locally only.
- It backfills the last 2 months once, then polls every 15 minutes while running. A "Sync now"
  button runs a poll at once.
- It never changes anything in an Inbox.

Out of scope for release one: web enrichment beyond the Company profile (job listings, salary
data, news, compiled research; see [ADR 0001](adr/0001-company-profiles-from-the-web.md)),
multiple users, guided onboarding, calendar sync (an .ics download per Interview instead), hosting, and reading the text of PDF or document attachments.

## 2. Stack and dev loop

Source: [Per-branch dev environment without restarts](https://github.com/rclark72/interview-tracker/issues/3).

- Rails 8, SQLite, Hotwire (Turbo and Stimulus), RSpec, Sidekiq with Redis. Ruby 3.3.14 as
  pinned in `.tool-versions`.
- WebMock blocks all network access in specs. Sidekiq runs in `fake` or `inline` testing mode so
  specs need no Redis.
- `bin/branch up <name>` creates a git worktree for a branch, copies main's database with
  `sqlite3 … "VACUUM INTO …"`, runs `bin/rails db:prepare`, picks a free web port and Redis port,
  writes a Caddy site block `<name>.localhost { reverse_proxy 127.0.0.1:<port> }`, runs
  `caddy reload`, and starts web, Sidekiq and a private `redis-server --save "" --appendonly no`
  with foreman. `bin/branch down <name>` stops them, removes the Caddy block and the worktree.
  `bin/branch reseed <name>` re-copies main's database and re-runs `db:prepare`.
- The scheduled 15-minute sync is gated by `SYNC_SCHEDULE`, which is off by default in branch
  worktrees. "Sync now" still works there and writes only to that branch's database.
- Plain `http://<name>.localhost:<port>` always works as a fallback. Safari resolves `.localhost`
  only from macOS 26; use Chrome or Firefox on older macOS.

## 3. Domain model

Source: [Domain model and record relationships](https://github.com/rclark72/interview-tracker/issues/5),
amended by later tickets.

| Record | Holds | Relationships |
|---|---|---|
| **Inbox** | provider (gmail, fastmail), address, app password (encrypted), status (connected, failing, not set up), last error | has many mailbox cursors and Emails |
| Mailbox cursor | mailbox name, `uidvalidity`, `last_uid` | belongs to an Inbox |
| **Email** | Message-ID, Gmail `X-GM-MSGID` / `X-GM-THRID` when present, In-Reply-To, References, From, To, Cc, date with zone, subject, direction (incoming or sent), raw source, prepared text, preparer version, whether it was cut, attachment list, bulk hint, processing state (unprocessed, checked, filtered), relevance and reason when checked | belongs to an Inbox; many to many with Opportunities (zero allowed) |
| **Filtered email** | an Email kept as headers only (sender, subject, date) with the rule that stopped it | an Email in the filtered state; no body is kept |
| **Opportunity** | Stage, Company (may be blank), Agency (optional), Role fields, offer note (free text), notes (free text), merged-into pointer | has many Stage changes, Interviews, Participants, Follow-ups, Emails |
| **Role** (fields on Opportunity) | title, level, location, remote, employment type (full-time, contract, contract-to-hire), compensation as stated, posting link, other details | not its own table |
| **Company** | name, email domains (several), merged-into pointer | has many Opportunities |
| **Agency** | name, email domains, merged-into pointer | has many Opportunities |
| **Contact** | name, email addresses (zero or more), current Company or Agency as a hint, merged-into pointer | has many Participants |
| **Participant** | part (recruiter, hiring manager, interviewer) | joins a Contact to an Opportunity |
| **Interview** | kind (phone screen, technical, onsite, other), status (proposed, scheduled, cancelled, done), start time with zone (blank when proposed), duration, calendar UID when from an invite, notes | belongs to an Opportunity; has many Contacts |
| **Stage change** | from Stage, to Stage, date, cause (Email or by hand) | belongs to an Opportunity |
| **Follow-up** | kind (Reply owed, Deadline, Prep, Thank-you, Own), what's asked, due date, source (Email, Interview or by hand), state (open, done, not needed), closed-by Email | belongs to an Opportunity |
| **Locked field** | record, field name | marks a field the owner edited |
| **Suggested change** | record, field, proposed value, source Email or Merge, state | for the Review list |
| **Flag** | the change made (record, before and after), reason, source Email, state (open, confirmed, undone) | for the Review list |
| **Merge suggestion** | two Opportunities, two Companies, two Agencies or two Contacts, reason, state (open, merged, not the same) | for the Review list |
| **Merge** | the record that carried on and the one merged away, by hand or automatic, source Email, what moved, state (merged, undone) | for Undo |
| Setting | Quiet period per Stage, LLM key (encrypted), model in use | singleton |

Rules that belong to the model:

- Stages: Prospect, Applied, Screening, Interviewing, Offer, Rejected, Withdrawn, Ghosted.
  Rejected and Withdrawn are final. Declining a Prospect makes it Withdrawn.
- A Company is recognised by its own domains, never by an ATS or a personal mail domain.
- Reapplying after an Opportunity closes starts a new Opportunity.
- Duplicate Opportunities, Companies, Agencies and Contacts are merged by hand, from a Merge
  suggestion or without one. Duplicate Opportunities, Companies and Contacts are also merged
  automatically when the tracker is sure (see [ADR 0004](adr/0004-every-merge-automatic-and-undoable.md),
  which keeps release one's strict rules for Opportunities (section 9) and merges Companies whose
  Company profiles match;
  contact profiles spec, section 8, for Contacts), and so are a Company or an Agency the owner
  renames to another's name: the renamed one goes into the one already called that, which keeps its
  name, with a Flag, and the name as typed becomes a Suggested change on it when it reads otherwise.
  A merge keeps every Email, Interview, Participant, Stage change and Follow-up from both sides.
  Every merge, by hand or automatic, is recorded and can be undone with no time limit (see
  [ADR 0004](adr/0004-every-merge-automatic-and-undoable.md)): the merged-away record, which is
  kept rather than deleted, gets back what it had, anything that arrived since stays on the one
  that carried on, and the pair is never merged automatically again, unless the owner later renames
  one of two Companies or Agencies to the other's name. Undoing a Company merge also undoes the
  Opportunity merges it caused, without marking those pairs, as the owner judged only the Companies.
  Every Company merge, by hand, automatic or from a rename, merges the Opportunities it leaves
  surely the same, each with its own Flag. Hand merges made before this was recorded stay permanent. When this shipped, a one-time pass
  merged, each with a Flag, the duplicates already in the tracker that these rules are sure of,
  Companies and Agencies made with one name before legal suffixes were set aside included.
- Every record links to the Emails it came from.

## 4. Secrets and Settings

Source: [Where inbox passwords and API keys live](https://github.com/rclark72/interview-tracker/issues/23).

- Inbox app passwords and LLM API keys are Active Record encrypted columns, set from a Settings
  page. No environment variables or Rails credentials hold them.
- `bin/setup` writes the three Active Record encryption keys once to
  `~/.config/interview-tracker/encryption.env` (mode 600), outside every repo. Every checkout,
  including branch worktrees, loads that file. If it is lost, the owner re-enters secrets.
- Specs use fixed test-only encryption keys committed in the test config and never load
  `encryption.env`.
- Settings page: per Inbox, the address, the app password and a "Test connection" button. For the
  LLM, the Anthropic API key; Claude Haiku 5.5 is the model in use, with no picker (Anthropic only
  for now, `docs/adr/0005-anthropic-only-for-now.md`).
  Quiet periods per Stage (section 11). Saved secrets are never shown again, only replaced.
- The app always boots. With nothing set up, a banner links to Settings. An Inbox with no password
  is skipped. A refused IMAP login marks the Inbox failing and shows a banner; a failing Inbox is
  not polled again until the owner saves a new password or presses Test connection. With no LLM
  key, Emails that passed the prefilter wait as unprocessed and run once a key is added.

## 5. Reading the Inboxes

Sources: [Email access for Gmail and Fastmail](https://github.com/rclark72/interview-tracker/issues/1),
[How follow-ups are found and closed](https://github.com/rclark72/interview-tracker/issues/15).

- IMAP with app passwords for both providers, through one adapter on `net-imap`. It grows out of
  `tools/sample_fetcher`'s `ReadOnlyMailbox`.
- Read-only is enforced in code and checked by a spec: `EXAMINE` only, `BODY.PEEK` only, no
  `STORE`, `EXPUNGE`, `MOVE`, `COPY` or `APPEND` anywhere.
- Gmail: `imap.gmail.com:993`, mailbox `[Gmail]/All Mail` (which already holds sent mail),
  de-duplicated on `X-GM-MSGID`. Fastmail: `imap.fastmail.com:993`, INBOX plus Sent.
- Sync keeps a `(uidvalidity, last_uid)` cursor per mailbox. A poll fetches `UID last_uid+1:*`.
  A missing cursor or changed UIDVALIDITY triggers a date-based `SINCE` scan, de-duplicated on
  Message-ID and `X-GM-MSGID`. The same `SINCE` path runs the first 2-month backfill.
- Headers are fetched first; the body is fetched only for Emails the prefilter passes, or that
  must be stored with text (sent mail in a linked thread, section 7).
- Polling: every 15 minutes while the app runs (when `SYNC_SCHEDULE` is on), plus "Sync now".
  Failing Inboxes are skipped.
- After the first backfill, the owner is prompted once to skim the Filtered emails' senders.

## 6. Prefilter

Source: [Prefilter rules for which emails reach the LLM](https://github.com/rclark72/interview-tracker/issues/18).

The prefilter favours recall. Rules are applied in this order:

1. **Always pass** if any of: the Email carries a calendar invite (`text/calendar` or `.ics`); the
   sender is on an ATS or scheduling host (Greenhouse, Lever, Ashby, Workday, BambooHR, iCIMS,
   SmartRecruiters, Jobvite, Workable, Calendly, GoodTime and similar, kept in a list file); the
   sender is a known Contact address or on a known Company's domain; the Email is in a thread
   already linked to an Opportunity.
2. Otherwise **stop** it if the sender address is on the noise list: exact addresses only, never
   whole domains, read from a file. Seeded with LinkedIn's `jobalerts-noreply`, `editors-noreply`
   and `messages-noreply`, plus Glassdoor, Jobot and talent500. `jobs-noreply@linkedin.com` stays
   off it.
3. Otherwise **pass** it if a keyword matches the subject or body (interview, recruiter,
   application, role, position, opportunity, availability, next steps, offer and similar).
4. Anything else becomes a **Filtered email**: headers only, with the rule that stopped it. The
   owner can send one on to the LLM by hand, which fetches its body.

Sent mail is never put through these rules. It reaches the LLM only through the narrow call in
section 8, while its thread links to an Opportunity with an open Deadline.

## 7. Preparing an Email for the LLM

Source: [Preparing an Email for the LLM](https://github.com/rclark72/interview-tracker/issues/22).

- **Body**: the text/plain part when present; otherwise HTML turned into text, dropping images
  and styles. Links stay as "text (url)" with URLs cut to 200 characters.
- **Quoted replies** ("On … wrote:", `>` lines, Outlook's From:/Sent: block, Gmail's quote block)
  are cut only when every earlier message in the thread is stored with its text. Otherwise the
  quote stays. Forwarded messages are never cut.
- **Signatures** are kept. Nothing else is stripped.
- **Length**: at most 12,000 characters after quote cutting. The start is kept with a
  "[cut: N characters left out]" marker, and the Email records that it was cut.
- **Attachments**: calendar invites are read by code (section 8). For any other attachment, only
  file name, type and size are passed.
- **Headers**: From, To, Cc (names and addresses), date with zone, subject, which Inbox, and a
  bulk-mail hint when `List-Unsubscribe` or `Precedence: bulk` is present.
- **Thread summary**, built by code: up to the 5 most recent earlier messages, each with date,
  sender, owner's or theirs, and the first 400 characters of its new text. Older ones are counted
  only. Filtered ones show headers only. The text of the owner's sent messages in linked threads
  is stored so it can appear here.
- The prepared text is saved on the Email with a preparer version number.

## 8. Extraction

Sources: [Extraction contract and matching emails to Opportunities](https://github.com/rclark72/interview-tracker/issues/6),
[Low-cost LLM options](https://github.com/rclark72/interview-tracker/issues/2),
[How follow-ups are found and closed](https://github.com/rclark72/interview-tracker/issues/15).

### Adapter

- `ruby_llm` with `with_schema` structured output; the model comes from Settings at call time.
  Claude Haiku 5.5, on Anthropic only for now (`docs/adr/0005-anthropic-only-for-now.md`; OpenAI
  GPT-6 Luna and Gemini 3.5 Flash-Lite were candidates). Reasoning effort set low.
- Every call stores the model, prompt version, raw answer, tokens and time.
- The pick of model and prompt is made by running the replay tool (section 13) once it exists.

### Calendar invites

Code reads `text/calendar` parts: UID, start with zone, duration, attendees, METHOD
(REQUEST, CANCEL) and SEQUENCE for reschedules. It passes them to the LLM, and the code's reading
wins over the LLM's for time, attendees, reschedule and cancellation.

### Matching an Email to candidate Opportunities

1. If the Email's thread (Message-ID, References, In-Reply-To, or Gmail thread id) already links
   to Opportunities, those are the candidates.
2. Otherwise build a shortlist of open Opportunities whose Company domain, Agency domain or
   Contact address matches the sender or recipients, or whose Company's name the subject or text
   names as whole words, with case, punctuation and legal suffixes aside (mail from a job board,
   an applicant tracking system or an Agency never comes from the Company's domain), plus the
   Agency's open Opportunities with a blank Company.
3. The LLM picks a candidate or `new`. With an empty shortlist it can only propose `new`. It never
   searches the whole database.

### The main call (one per incoming Email that passed the prefilter)

Input: the prepared Email, the thread summary, code's invite reading, and each candidate
Opportunity with its fields, open Interviews and open Deadlines.

Output (every confidence is high, medium or low, never a number):

- `relevant`, `reason`
- `opportunities[]`, each with
  - `match`: candidate id or `new`, with confidence
  - `company`, `agency`: name and domain
  - `role`: title, level, location, remote, employment type, compensation as stated, posting
    link, other details
  - `stage_change`: new Stage, supporting sentence, confidence; or null
  - `participants[]`: name, email, part, the Company or Agency they work for
  - `interviews[]`: open Interview id or `new`, kind, status, start with zone, duration, names
    of the people in it, confidence
  - `follow_ups[]`: kind (Reply owed or Deadline), what's asked, due date or null, supporting
    sentence, confidence. A Deadline with no date is reported as a Reply owed.
  - `completed_follow_ups[]`: id of an open Deadline, supporting sentence, confidence

### The narrow sent-mail call

For an owner's sent message whose thread links to an Opportunity with an open Deadline, or that
goes to its Company, Agency, Contacts or an ATS while a Deadline is open. Same preparation; the
call is told it is the owner's own message, gets only that Opportunity's open Deadlines, and can
return only `completed_follow_ups`.

## 9. Applying extraction results

Source: [Extraction contract and matching emails to Opportunities](https://github.com/rclark72/interview-tracker/issues/6).

- `relevant: false` marks the Email a Lookalike, checked, with the reason.
- Changes take effect at once. A **Flag** is raised for the owner to confirm or undo when the
  confidence is low, the Email starts a new Company or Agency, the shortlist had more than one
  candidate, or the Stage moves to Offer, Rejected or Withdrawn.
- Empty fields are filled, on any Opportunity including a final one. A field that already has a
  value, or is a **Locked field**, gets a **Suggested change** instead.
- A hand edit locks that field. The owner can unlock it.
- Stage changes only move forward: to the next Stage, or to Rejected or Withdrawn. Nothing leaves
  Rejected or Withdrawn. A new related Email on a Ghosted Opportunity returns it to the Stage it
  had before.
- An Email that names several openings starts one Prospect per opening, only when written to the
  owner personally. Mass alerts and mailshots are Lookalikes.
- An undisclosed Company: the Opportunity starts with a blank Company, linked to the Agency, and
  the Agency's hint goes in the Role's other details.
- A Contact known only by name is reused only if already on that Opportunity or working at that
  Company; otherwise a new Contact is made. A later address is added to that Contact.
- A Contact's parts on an Opportunity only grow from email. The owner can set them by hand when
  email got one wrong; that locks them, and email adds no other part for that Contact there until
  the owner unlocks them.
- With no invite, an Interview with no firm time is proposed. Reschedules move the same Interview.
- A screen is Screening. An invite from a recruiter that names no one from the hiring team is a
  phone screen, whatever form it takes (call, video, recorded or AI-platform interview), and an
  Email naming Interviewing whose only Interviews are phone screens names Screening instead.
- An **Automatic merge** when a newly revealed Company has exactly one other live Opportunity
  with a similar or blank Role title, or when two live Opportunities at one Company, whatever their
  Agencies, have either the same Role title or, as the only two live there, a blank one on
  either side. A merge settles fields as every Merge does (section 12).
  Otherwise a **Merge suggestion** when two open Opportunities share a Company and have similar
  Role titles, or a newly revealed Company already has an open Opportunity. See
  [ADR 0004](adr/0004-every-merge-automatic-and-undoable.md), which states these rules for
  Opportunities.
- A **Merge suggestion** too, whenever a record is made or changed (by email or by hand), for two
  Companies or two Agencies whose names are close but not the same once case, punctuation and
  legal suffixes are ignored (every word of one is in the other: "Acme" and "Acme Robotics"); two
  Contacts at one Company or Agency with the same first name, one known by first name only; and
  two Contacts at one Company or Agency with the same full name whose confirmed Contact profiles
  differ, which are never merged automatically (see
  [ADR 0004](adr/0004-every-merge-automatic-and-undoable.md)). Not the same keeps a pair apart for
  good: it is never suggested again nor merged automatically, unless the owner renames one of two
  Companies or Agencies to the other's name, which is their newer word.

## 10. Follow-ups

Source: [How follow-ups are found and closed](https://github.com/rclark72/interview-tracker/issues/15).

| Kind | Made by | Default due | Closes by itself when |
|---|---|---|---|
| Reply owed (incl. sending times) | LLM, from an Email | the date asked, else 1 working day after the Email | the owner sends a message in the same thread after the ask |
| Deadline | LLM, from an Email | its stated date | an incoming Email says it was done, or the narrow sent-mail call reports it |
| Prep | code, per scheduled Interview | day before the Interview | the Interview starts |
| Thank-you | code, per Interview that took place | day after the Interview | the owner mails anyone in that Interview within 2 days |
| Own | the owner | set by hand | never |

- At most one open Reply owed per thread; a Deadline is added only if no open Deadline on that
  Opportunity has the same date.
- Every open Follow-up closes when the Opportunity reaches a final Stage. Prep and Thank-you also
  close when their Interview is cancelled.
- Closing by hand is Done or Not needed. Both stay in the timeline. An automatic close shows
  "closed by" with a link to the Email and a Reopen button.
- No Flags for Follow-ups. Due dates are fixed, not settings.
- Sent mail is matched by headers and thread links only, to close Reply owed and Thank-you.
- Backfill: closing rules run over backfilled sent mail; anything still open and due more than
  14 days ago closes as Not needed; no Prep or Thank-you for Interviews more than 2 days past.

## 11. Quiet period and Ghosted

Sources: [When an Opportunity becomes Ghosted](https://github.com/rclark72/interview-tracker/issues/13),
[How follow-ups are found and closed](https://github.com/rclark72/interview-tracker/issues/15).

- One Quiet period per open Stage, editable in Settings. Defaults: Applied 30 days, Screening 14,
  Interviewing 14, Offer 10. Prospect never becomes Ghosted.
- The clock restarts on any incoming Email related to the Opportunity, on a hand Stage change,
  and when a scheduled Interview takes place (counting from its time). Proposed Interviews and the
  owner's sent mail do not restart it.
- An open Reply owed or Deadline pauses it; when the last one closes, the clock restarts then.
- When it runs out, the Opportunity moves to Ghosted with a Flag. Moves made during the first
  backfill are not Flagged. Undoing the Flag is a hand Stage change.
- "Waiting on them" is computed, not stored: an open Opportunity past Prospect with no open
  Follow-up and no scheduled Interview, shown as "quiet since <date>, Ghosted on <date>".

## 12. Tracker UI

Source: [Tracker UI](https://github.com/rclark72/interview-tracker/issues/7). The throwaway
prototype is `prototypes/tracker-ui/index.html` on branch `claude/project-thread-noka08`
(variants D and E).

### Home

- A 7-day week strip: an Overdue column, then one column per day with scheduled Interviews and
  Follow-ups due that day. Today is outlined.
- Below it, a board: one column per open Stage (Prospect, Applied, Screening, Interviewing,
  Offer) and one Closed column (Rejected, Withdrawn, Ghosted).
- A card shows the Company (initials in a colour), the Agency, the Role title, and what's next:
  the next Interview, else the owner's next Follow-up (pink when overdue), else "Waiting on them"
  in grey. A dot means it has open review items.
- Dragging a card to a column is a hand Stage change; dropping on Closed asks which final Stage.
  Dragging a card onto another opens the hand merge dialog for the two.
- A header button with the count opens the Review list drawer. A "Sync now" button runs a poll.

### Opportunity page

- Hero band in the Company's colour: name, Role summary, Stage select, "Merge with…".
- Stage stepper Prospect → Applied → Screening → Interviewing → Offer, each with its date, one dot
  per Interview (filled done, outlined scheduled, dashed proposed): every Interview under Screening
  until the Opportunity reaches Interviewing, then phone screens under Screening and every other
  kind under Interviewing. A closed
  Opportunity ends on a red (Rejected) or grey (Withdrawn, Ghosted) marker.
- Main column: its review items, Merge suggestions about its Company, its Agency or anyone taking
  part in it included; What's next (Follow-ups with source and due date, Done / Not
  needed, Reopen, "Add a follow-up"); Interview cards (kind, time, people, notes, .ics download);
  Notes (free text: prep, and anything about the Company); the timeline of Emails, Stage changes,
  Interviews, closed Follow-ups and Merges ("Merged with X · Undo") of this Opportunity, its
  Company and anyone taking part in it (Companies and Contacts have no page of their own); then its Conversations (below). The timeline keeps one line per related Email, leaves out the
  owner's sent replies, and each Email line jumps to that message among the Conversations.
- Side column: Company panel (the Company's and the Agency's names, each to rename, domains,
  People with their parts, one line per person with "Parts…" to correct them and "Merge…", other
  Opportunities at the same Company or Agency, the Company profile, "Merge with another Company…"
  and "Merge with another Agency…"), then the Role fields and the offer note.

### Conversations on the Opportunity page

- Every Conversation holding at least one Email related to the Opportunity, in full: incoming
  Emails and the owner's sent replies. Newest Conversation (by its latest message) first, and it
  starts open; older ones fold to one line: subject, message count, last sender and date, and the
  first words of the latest message. Inside one, messages run newest to oldest.
- A message shows its plain text, taken from the stored raw source (the text/plain part, else the
  HTML turned into text), never the LLM's prepared text. Quoted earlier messages fold behind
  "show quoted text". Nothing is loaded from the web: no HTML as sent, no remote images. Web
  addresses in the text become links, shown short (host and path, cut to 40 characters, "…"
  where anything is left out) and opening the whole address in a new tab.
- Attachments are listed by name, type and size, with no download.
- A Gmail message links to its original in Gmail, built from its `X-GM-MSGID`. Fastmail messages
  get no link.
- A message in the Conversation that relates to no Opportunity, or only to another one, stays in
  place with a quiet tag ("Lookalike", "about Globex") and no actions.
- A Conversation that also belongs to another Opportunity shows in full on both pages, with an
  "also on" link to each other Opportunity.
- A message without text shows its headers and why: a Filtered email names the rule that stopped
  it and offers "send on to be checked"; one whose source is not fetched yet says so.
- Out of scope: relinking an Email to an Opportunity by hand, attachment downloads, HTML as sent.

### Fields, review and merges

- Click a value to edit it. Editing locks it, shown with a padlock badge; clicking the badge
  unlocks it. Renaming a Company or an Agency to a name another already has, legal suffix and
  punctuation aside, merges the renamed one into it, with a Flag
  ([ADR 0004](adr/0004-every-merge-automatic-and-undoable.md)).
- A Suggested change shows under its field as "Email says X: use it / keep mine" ("The Merge
  brought X" for one a Merge left), and on the Review list with its source Email or Merge. A
  Company's name shows its own under the Company name, an Agency's name under the Agency, and a
  Contact's name under that person in People and on each Interview. When both an Email and a Merge have one open on a field, the
  newest of each shows. Undoing a Merge removes the Suggested changes it left, and puts back the
  value of one the owner used unless the field has changed since.
- Review list drawer: Flags (Confirm / Undo), Suggested changes (Use it / Keep mine), Merge
  suggestions (Merge… / Not the same), each linking to its Opportunity and source Email. The Flag
  of an Automatic merge of two Contacts links to, and shows on the page of, the latest Opportunity
  not merged away that the Contact who carried on takes part in; on none, it links nowhere. A Merge
  suggestion of two Companies, Agencies or Contacts names them instead ("Companies: Acme and Acme
  Robotics", "Contacts at Acme: Sarah (sarah@acme.example) and Sarah Chen"), and Merge… opens that
  kind's merge. An Opportunity's page shows, among its review items, the Merge suggestions about
  its Company, its Agency and anyone taking part in it too.
- A hand merge opens as a dialog over the page it starts from (the address also works as a page).
  Picking the other record shows Home board cards: Suggested first with the reason, then the same
  Company, then everything else, with a search box. Then one confirm screen shows which one
  carries on and which goes into it, with what each brings along counted, the fields filled in
  from the other, and the conflicts that will become Suggested changes. No details are picked
  ([ADR 0004](adr/0004-every-merge-automatic-and-undoable.md)): the one that carries on keeps its
  filled values and takes the other's where its own are empty; where both differ, the other's
  becomes a Suggested change from the Merge, and a Locked field keeps the owner's value. The
  Opportunity furthest along carries on, or the older one on a tie (Rejected and Withdrawn count
  as furthest, Ghosted as just short of the Stage it came from), and its Stage is shown, not
  picked. The only question is which Contact profile is theirs, when two Contacts each have a
  different confirmed one. Merging closes the dialog and leaves the owner where they were. Hand
  merges also exist for Companies, Agencies and Contacts, from the Company panel and the People
  list; every kind follows the same rules.
- Every merge can be undone from the timeline ("Merged with X · Undo"), and an Automatic merge also
  from its Flag; either Undo answers both. A merge of a Company, Agency or Contact that is on no
  Opportunity any more, so on no timeline, shows at the foot of the Review list drawer instead,
  under "Merges on no Opportunity", not counted among the items waiting.
- Filtered emails have a page: sender, subject, date, the rule, and "Check this email".

## 13. Replay and evaluation

Source: [Replay and evaluation tool](https://github.com/rclark72/interview-tracker/issues/19).

- `bin/rails replay` runs the app's real prefilter, preparation, extraction and applying code,
  the sent-mail call, the Follow-up rules and the Quiet period over the samples in `SAMPLES_DIR` (default `~/interview-tracker-samples`) and refuses to run if that
  folder is inside a git repository, sharing the sample fetcher's check.
- It reads LLM keys and the model from the checkout's real database, then switches to an empty
  throwaway database and feeds the samples in date order, as of each sample's own date, as mail
  arriving after the first backfill. It never writes the real database.
  `--model` overrides the model for one run.
- Classification: `relevant` against `label`; missed interview Emails and passed Lookalikes are
  counted separately and listed, missed interview mail first.
- Extraction: after each Email, the matched Opportunity is checked against `company` (case,
  punctuation and legal suffixes such as "Inc"/"Ltd" ignored), `role` (close title match) and
  `stage` (exact). Every message of a labelled thread must land on the same Opportunity. Stage
  changes, Participants, Interviews and Follow-ups are shown, not scored. Stage is read straight
  after the Email is applied, so a later move to Ghosted doesn't change its score.
- `company` is compared by the tracker's own name rule (section 8, `OrganizationName`), not a copy
  kept for scoring. The tracker treats "Acme" and "Acme, Inc." as one Company, so a label naming
  one and an Opportunity at the other is a correct match, and a second rule would drift from the
  one the app runs. The rule has its own specs, so a mistake in it is caught there rather than
  hidden by the score.
- Each run is saved in the samples folder with model, prompt version, raw answers, tokens and
  time. The Markdown report shows total cost from a price table in the app and, at the top, which
  Emails changed since the previous run or a named run.
- Answers are reused when model, prompt version and prepared text are unchanged, and for a
  sent-mail call the Opportunity and open Deadlines it was given; `--fresh` forces new calls.
- About 10 synthetic Emails are committed with their own labels (blunt rejection, vague
  rejection, ATS rejection, offer, comp call, reference request, owner withdrawing, agency says
  filled, and similar), scored separately and marked synthetic. They live in `replay/synthetic/`,
  are replayed by every full run from their own empty database, and are reported in a separate
  "Synthetic Emails" section.
- `--prefilter-only` runs the rules with no LLM call, treating earlier labelled interview Emails'
  senders and threads as known, and reports the deciding rule for each. It exits non-zero if any
  labelled interview Email is stopped. Otherwise replay reports only, with no thresholds and no
  CI.

## 14. Build slices

Each slice is one implementation issue, sized for one agent session. "Needs" lists the slices
that must merge first, also wired as GitHub issue dependencies. The owner chose extraction first
(2026-12-08): the pipeline and replay land before the tracker UI. The issues carry the detail;
this list is the order.

| # | Slice | Needs |
|---|---|---|
| S1 | [Rails app skeleton](https://github.com/rclark72/interview-tracker/issues/27) | none |
| S2 | [Per-branch dev environment (`bin/branch`)](https://github.com/rclark72/interview-tracker/issues/28) | S1 |
| S3 | [Domain records and Stage rules](https://github.com/rclark72/interview-tracker/issues/29) | S1 |
| S4 | [Inboxes, IMAP adapter and Email storage](https://github.com/rclark72/interview-tracker/issues/30) | S3 |
| S5 | [Settings page and encrypted secrets](https://github.com/rclark72/interview-tracker/issues/31) | S4 |
| S6 | [Backfill, polling and Sync now](https://github.com/rclark72/interview-tracker/issues/32) | S5, S7 |
| S7 | [Prefilter and Filtered emails](https://github.com/rclark72/interview-tracker/issues/33) | S4 |
| S8 | [Email preparation and thread summary](https://github.com/rclark72/interview-tracker/issues/34) | S4 |
| S9 | [Calendar invite reading](https://github.com/rclark72/interview-tracker/issues/35) | S4 |
| S10 | [LLM adapter, matching shortlist and extraction call](https://github.com/rclark72/interview-tracker/issues/36) | S5, S8, S9 |
| S11 | [Applying results: fields, locks, Suggested changes, Flags, Stages](https://github.com/rclark72/interview-tracker/issues/37) | S10 |
| S12 | [Applying results: Contacts, Interviews and Merge suggestions](https://github.com/rclark72/interview-tracker/issues/38) | S11 |
| S13 | [Replay: prefilter-only mode](https://github.com/rclark72/interview-tracker/issues/39) | S7 |
| S14 | [Replay: full run, scoring, reuse and cost](https://github.com/rclark72/interview-tracker/issues/40) | S12, S13 |
| S15 | [Synthetic replay cases](https://github.com/rclark72/interview-tracker/issues/41) | S14 |
| S16 | [Pick the LLM and prompt](https://github.com/rclark72/interview-tracker/issues/42) | S15 |
| S17 | [Follow-ups](https://github.com/rclark72/interview-tracker/issues/43) | S12 |
| S18 | [Quiet period and Ghosted](https://github.com/rclark72/interview-tracker/issues/44) | S17 |
| S19 | [Home: week strip and Stage board](https://github.com/rclark72/interview-tracker/issues/45) | S3 |
| S20 | [Opportunity page and field locking](https://github.com/rclark72/interview-tracker/issues/46) | S19 |
| S21 | [Review list drawer](https://github.com/rclark72/interview-tracker/issues/47) | S11, S20 |
| S22 | [Hand merges](https://github.com/rclark72/interview-tracker/issues/48) | S21 |
| S23 | [Filtered emails page and send-on](https://github.com/rclark72/interview-tracker/issues/49) | S7, S19 |
| S24 | [Follow-ups and Waiting on them in the UI](https://github.com/rclark72/interview-tracker/issues/50) | S18, S20 |

## 15. Specs for first run, the walkthrough and demo

Moved to section 9 of the [onboarding spec](onboarding-spec.md).
