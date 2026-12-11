# Contact profiles and interviewer briefs: spec

The build-ready spec for **Contact profiles** (what LinkedIn and the web say about the people the
owner interviews with) and **Interviewer briefs** (an LLM-written read on each of them for each
Interview), assembled from every decision on
[Map: Insight on interviewers from LinkedIn](https://github.com/rclark72/interview-tracker/issues/145).
Each section links the ticket that holds the full reasoning. Domain terms are defined in
[GLOSSARY.md](../GLOSSARY.md): **Contact profile**, **Possible match**, **Owner profile**,
**Interviewer brief** and **Apify key** are already there. The privacy and data decisions are
[ADR 0003](adr/0003-contact-profiles-from-linkedin-through-apify.md). Company profiles
([ADR 0001](adr/0001-company-profiles-from-the-web.md), `CompanyProfileLookup`,
`LookUpCompanyProfileJob`, `LlmKeyCatchUpJob`) are the pattern to follow throughout.

Material this spec points at, never merged:

- Prototype (variant A): [`claude/project-thread-5n1qcj` at d7dd4a5](https://github.com/rclark72/interview-tracker/tree/d7dd4a5),
  `/opportunities/2?variant=A&state=…` on the demo data. Screenshots are in the project files under
  `contact-profiles-prototype/` (`A-on-the-interview.png`, `A-matches-on-the-card.png`, `A-phone.png`).
- Research: project files `linkedin-insights-map/research/01-apify-actors.md` (actors, inputs,
  endpoints, errors, with sources) and `02-sample-profiles.md` (the shape of real records).

Where this spec makes a call the map didn't, it says **(spec's call)** so review can catch it.

## 1. What this is

- Every **Contact** on an **Interview**, and every hiring manager, can get a **Contact profile**
  from their public LinkedIn page, fetched through Apify on the owner's own account.
- The tracker searches for **Possible matches**, the owner confirms one (or pastes a URL), and the
  full profile is then fetched in the background.
- Each Interview gets an **Interviewer brief** per Contact on it, written by a stronger model of the
  provider in use, from the Contact profile, a one-off web search about the person, the Role, the
  Company profile, the Interview and the owner's own **Owner profile**.
- It all shows on the Interview, which becomes a wide row on the Opportunity page.
- The whole feature is optional and hidden until an **Apify key** is saved.

Out of scope: Agency recruiters' profiles; actors that need LinkedIn cookies or a login; scheduled
refreshes; email-address lookups through Apify ("Full + email search"); the Apify key in the
first-run checklist; a bulk "delete all LinkedIn data" button.

## 2. Apify: actors, calls and errors

Sources: [Apify actors](https://github.com/rclark72/interview-tracker/issues/146),
[Sample profiles](https://github.com/rclark72/interview-tracker/issues/147),
[Faking Apify in tests](https://github.com/rclark72/interview-tracker/issues/160),
[The Apify key](https://github.com/rclark72/interview-tracker/issues/153),
[ADR 0003](https://github.com/rclark72/interview-tracker/issues/157).

**Actors** (only ones that need no LinkedIn login or cookies):

| Use | Actor | Input | Cost |
|---|---|---|---|
| Search for Possible matches | `harvestapi/linkedin-profile-search-by-name` (`CP1SVZfEwWflrmWCX`) | `profileScraperMode: "Short"`, `firstName`, `lastName`, `currentCompanies: [<Company LinkedIn URL>]` when there is one, `strictSearch: true`, `maxPages: 1` | $0.004 per page of up to 10 |
| Fetch a Contact or Owner profile | `harvestapi/linkedin-profile-scraper` (`LpVuK3Zozwuipa5bp`) | `profileScraperMode: "Profile details no email ($4 per 1k)"` (the cost text is part of the value), `queries: [<profile URL>]` | $0.004 per profile |

**One client, `ApifyClient`**, in `app/services/`, the one place the app talks to Apify (as
`LlmClient` is for the LLM). Token as `Authorization: Bearer`. Every actor call is a run, never the
one-shot `run-sync-get-dataset-items` (it stops at 300 s and gives no run id to delete):

1. `POST /v2/acts/{actor}/runs?waitForFinish=60` with the input as the body.
2. `GET /v2/actor-runs/{id}?waitForFinish=60` until the run is `SUCCEEDED`, up to a set limit
   (**spec's call**: 3 minutes in all; real calls took 2 to 8 s).
3. `GET /v2/datasets/{defaultDatasetId}/items`.
4. `DELETE /v2/actor-runs/{id}` once the items are copied (ADR 0003). A failed delete is logged and
   doesn't fail the call. Check Apify's delete-run endpoint again when building.

**What can go wrong**, and the two paths it takes:

- **The key is to blame**, which marks the Apify key failing (section 3): 401; any 402 except
  `actor-memory-limit-exceeded` (no credit, plan limit).
- **Couldn't reach LinkedIn**, retried a few times in the background, then shown: 402
  `actor-memory-limit-exceeded`, 429, a run that ends `FAILED`, `TIMED-OUT` or `ABORTED`, a run still
  going at the limit, connection timeouts and network errors (`NetworkErrors`).
- An empty dataset is not an error: a search with no results, or a profile that's gone (section 5).

## 3. The Apify key and the Owner profile in Settings

Sources: [The Apify key](https://github.com/rclark72/interview-tracker/issues/153),
[What goes in an interviewer brief](https://github.com/rclark72/interview-tracker/issues/150),
[ADR 0003](https://github.com/rclark72/interview-tracker/issues/157).

**The key.** A new optional "Apify key" field in Settings, stored encrypted with the other keys,
with a link to where it's found in the Apify console. Under it, one line: "Looks up the public
LinkedIn profiles of people you interview with, through your Apify account. How you use it is up
to you." Without a key every part of this feature is hidden, and the Interview rows show names only.

**Tested on save, for free**, as Brandfetch and the LLM key are (`KeyTestResult`):

- `GET /v2/users/me`: 401 means a wrong key.
- `GET /v2/users/me/limits`: the monthly limit minus what's been spent.

| Outcome | Shown |
|---|---|
| Works | green, "$X of $Y left this month" |
| Wrong key | pink, links to the console's API keys page |
| No credit left this month (spent ≥ limit) | pink, links to the console's billing page |
| Couldn't reach Apify | no network |

Each failure ends "Saved anyway, so you can Test again". **Test again** is always there.

**Working or failing**, like the LLM key: a failed test marks it failing, and so does a real call
the key is blamed for (section 2). It works again when a new key is saved or a test passes. The
status sits beside the field; there is no banner across the app.

**The Owner profile.** Next to the key, an optional "Your LinkedIn URL" field. Saving a URL fetches
it with the full-profile actor (same URL rules as a pasted Contact URL, section 4). Settings shows
the Owner profile's photo, name, headline and when it was looked up, with **Look up again**, and
"Apify key failing" when it waits on the key. Looking it up again rewrites every brief on a
proposed or scheduled Interview (section 7). Clearing the URL deletes the Owner profile
(**spec's call**). Without one, briefs leave out common ground.

## 4. Possible matches: finding the right person

Sources: [Matching a Contact](https://github.com/rclark72/interview-tracker/issues/148),
[Contact profiles when a Contact changes Company or is merged](https://github.com/rclark72/interview-tracker/issues/156).

**Who is eligible**: a Contact who works for a **Company** and is on a proposed or scheduled
Interview, has the hiring manager part on an open Opportunity, or takes part in an Opportunity at
Interviewing in any part or on any of its Interviews, whether or not one is scheduled. Never someone
at an **Agency**.

**When the search runs on its own**: when an eligible Contact also has a full name (at least two
words) and their Company's Company profile has a LinkedIn URL, at the moment they become so: put on
an Interview, given the hiring manager part, given any part in an Opportunity at Interviewing, their
Opportunity reaches Interviewing, or their name or Company changes. Anyone else eligible
gets a **Find on LinkedIn** button and no automatic search.

**Inputs**: the Contact's name split at the last space into first and last name, plus the Company
profile's LinkedIn URL as `currentCompanies`. No location or job title.

- **No Company LinkedIn URL**: the button runs a name-only search, and its results carry "No company
  filter, so these may be strangers", with "Paste their LinkedIn URL" alongside.
- **Email-only Contacts** (no name): no search and no button, only "Paste their LinkedIn URL". Once
  a name arrives, from the owner or an Email, the rules above apply.

**Showing them**: each Possible match shows photo (LinkedIn's link, falling back to initials when
it fails to load), name, headline, location, the LinkedIn URL slug, and "Open on LinkedIn".
Initial-only names (a hidden last name) are shown as they are; the slug is what confirms them.
Choices: **This is them**, **None of these**, or **Paste their LinkedIn URL**.

**Rules**:

- The owner always confirms, even with one match. Nothing is confirmed automatically.
- Possible matches are kept on the Contact, so reopening doesn't search again. URLs the owner has
  rejected ("Not them", or every match shown when they said "None of these") are never offered
  again for that Contact, and are dropped from search results.
- **None of these** marks the Contact not found, with **Search again** and **Paste their LinkedIn
  URL**.
- The tracker searches again on its own only when the Contact's name or Company changes, and then
  drops the old Possible matches first.
- **Pasted URLs**: only `linkedin.com/in/…` profile URLs, normalised to
  `https://www.linkedin.com/in/<slug>` (no query, no trailing slash, any subdomain such as `uk.`
  accepted). Anything else is refused inline. A paste counts as confirmed.
- **One profile, two Contacts**: confirming or pasting a URL that is already another Contact's
  Contact profile merges the two automatically, or asks "This is already {other Contact}. Merge
  them?" of two called not the same, or when the Contact it is for has a different confirmed one
  (section 8). Two Contacts never share one.
- **Confirming** (This is them, or a paste) creates the Contact profile and starts the lookup at
  once (section 5).

**Company and Agency changes**. A Contact's Company or Agency is a hint that each Email can
overwrite, so a change is weak evidence:

- A confirmed Contact profile stays as it is: no search, no lookup. "LinkedIn says they work at X"
  (section 5) covers a disagreement.
- Unconfirmed Possible matches are dropped and the search runs again (or the button shows, if the
  new Company has no LinkedIn URL). Rejected URLs stay remembered.
- To an Agency: searches stop and Possible matches are dropped; a confirmed profile and its briefs
  stay. From an Agency to a Company: the usual rules apply.
- A Company merge isn't a Company change: no new search, unless a Contact becomes eligible because
  the kept Company has a LinkedIn URL, when they are searched as usual.
- Briefs are not rewritten on a Company change.

## 5. The Contact profile

Sources: [What a Contact profile keeps](https://github.com/rclark72/interview-tracker/issues/149),
[ADR 0003](https://github.com/rclark72/interview-tracker/issues/157).

A Contact profile exists only once a match is confirmed. One per Contact; one per LinkedIn URL.

**What it shows**, on the Interview row's "LinkedIn profile" fold: photo, headline, location,
current position (title, company, since when), past experience (title, company, dates), education,
About when present, up to 10 skills, a link to the LinkedIn page, and when it was looked up. Never
connection or follower counts, open to work, premium, recommendations or "people also viewed".

**What it stores**:

- Columns only for what the tracker looks up or checks: LinkedIn URL and slug, name, headline,
  location, current title, current company name, current company LinkedIn URL, status, failure
  reason, looked-up time.
- The full raw record, kept whole as JSON. Experience, education, About and skills are read from it
  for display.
- A small copy of the photo, made at lookup time, because LinkedIn's photo links expire in weeks.
  There's no Active Storage in this app, so (**spec's call**) the bytes go in a blob column, at most
  about 100 KB, served by a small controller with long cache headers. No photo: initials.
- Web findings (section 6).

**Name**: LinkedIn's name fills the Contact's name only when it is blank. Otherwise it never changes
it and makes no Suggested change. The owner can't edit a Contact profile.

**"LinkedIn says they work at X"**: shown at the top of the profile when its current company is
neither the Contact's Company's name (case, punctuation and legal suffixes such as "Inc" aside, as
the tracker matches Company names) nor its LinkedIn URL, with "Not them".

**Looking up**: a background job (`LookUpContactProfileJob`, like `LookUpCompanyProfileJob`) runs
the full-profile actor. **Look up again** replaces the raw record, columns, photo and web findings
entirely, with no history; what was shown stays until the new answer lands.

**Failures**, and in each what the profile showed before stays:

1. **Couldn't reach LinkedIn** (section 2): retried a few times in the background, then
   "Couldn't reach LinkedIn" with **Look up again**.
2. **Not found** (an empty dataset): "LinkedIn has no profile at this address", with **Paste their
   LinkedIn URL** and **Search again**.
3. **The key is to blame**: "Waiting for your Apify key"; looked up on its own once the key works
   (section 9).

**"Not them"** on a confirmed profile deletes its facts, raw record, photo and web findings, and
every brief built from it (done and cancelled Interviews too). Its URL is remembered so it's never
offered for that Contact again, and the Possible matches show again. Deleting a Contact deletes all
of it. Nothing else expires (ADR 0003).

## 6. Web findings about a Contact

Source: [What goes in an interviewer brief](https://github.com/rclark72/interview-tracker/issues/150).

- Run **once per Contact profile lookup**, right after the profile arrives, not per brief. The
  stronger model (section 7), with at most 3 web searches, anchored on the name and current Company
  from the confirmed profile. Anthropic caps the searches on the tool (`max_uses`) and OpenAI on
  the response (`max_tool_calls`); Gemini's Google Search takes no cap, so there the instructions
  alone ask for at most 3.
- A finding is kept only if its source names both the person and their current or past Company.
  Professional work only: talks, articles, blog posts, podcasts, open-source work, patents and press
  quotes. Never personal social media, family, home, health or politics.
- Each finding is a short line with its source URL, stored with the Contact profile (JSON), replaced
  on Look up again, deleted on "Not them", and reused by every brief for that person.
- A key that can't search (Settings' `*_key_can_search`, for example a free Gemini key): no web
  findings, and no warning anywhere but Settings.
- Shown only through the brief's linked bullets, not separately on the profile (**spec's call**).

## 7. Interviewer briefs

Source: [What goes in an interviewer brief](https://github.com/rclark72/interview-tracker/issues/150).

**One per Interview per Contact**, written by `InterviewerBriefWriter` in a background job. A
hiring manager on no Interview gets a Contact profile and no brief.

**Sections, and nothing else**, about 150 to 250 words, mostly bullets:

1. **Who they are**: their job and how long they've been there, in two lines, saying plainly when
   they work in recruiting or talent acquisition.
2. **Common ground**: only facts in both their profile and the Owner profile (employers, schools,
   places, skills). Left out when there are none. Without an Owner profile it's replaced by "Add
   your LinkedIn URL in Settings to see common ground", linking there.
3. **Likely to probe**: from the Role, their job, and the Interview's kind and notes. For talent
   acquisition, screening topics: motivation, compensation, timeline and logistics.
4. **Openers**: two or three questions to ask them.

Every bullet based on a web finding links its source; bullets from LinkedIn need none. The brief
never guesses, and says briefly when the profile is thin.

**Inputs**: the Contact profile (with experience descriptions, skills and web findings), the Role,
the Company profile's summary, the Interview's kind and notes, and the Owner profile. Not Emails or
Conversations. Structured output through `LlmClient#call` with a schema, stored as JSON with the
model used and when it was written.

**The stronger model**: a fixed model per provider, with the same key and no new setting. Briefs
and web findings use it; extraction stays on the model in Settings. Check the exact ids again when
building:

| Provider | Model | Price (in / out per million tokens) |
|---|---|---|
| Anthropic | Claude Sonnet 5.5 (`claude-sonnet-5-5`) | $2 / $10 |
| OpenAI | GPT-6.2 Sol (`gpt-6.2-sol`) | $2 / $10 |
| Google | Gemini 3.6 Flash (`gemini-3.6-flash`) | $1.50 / $7.50 ($0.75 / $3.75 until 2026-12-31) |

The ids were checked on 2026-12-09 against each provider's model page and ruby_llm's registry;
the sources are beside `Setting::STRONGER_MODELS`.

Cost: about 4K tokens in and 600 out, about $0.015 a brief on Sonnet 5.5; web findings add $0.03 to
$0.06 once per Contact.

**When it's written**:

- On its own when the Contact profile arrives (after its web findings), for every proposed or
  scheduled Interview the Contact is on, and when the Contact is put on such an Interview later.
- Again on its own when the Contact profile or the Owner profile is looked up again, and when the
  owner presses **Rewrite**.
- Not on edits to the Role or notes.
- Done and cancelled Interviews keep their briefs as they were.
- While the LLM key is failing, briefs wait ("LLM key failing" in the brief) and catch up through
  `LlmKeyCatchUpJob`, as Company profiles do. While it writes: "Writing the brief".
- Any other failure is tried a few times, then says "Couldn't write the brief", with **Rewrite**;
  the Owner profile's first lookup rewrites briefs as a lookup again does (**spec's call**).

**Deleted** by "Not them" on its Contact profile, with that profile.

## 8. Contact merges and Interview folds

Source: [Contact profiles when a Contact changes Company or is merged](https://github.com/rclark72/interview-tracker/issues/156).

- **Merge confirm screen**: when both Contacts have a confirmed Contact profile and the two
  differ, it asks "Which LinkedIn profile is theirs?", defaulting to the kept side's. This is the
  only pick in any merge ([ADR 0004](adr/0004-every-merge-automatic-and-undoable.md)). With only one
  confirmed, that one is kept; with neither, the kept side's. The profile not kept is deleted and
  its URL remembered as "Not them" for the merged Contact.
- **Automatic merges** ([ADR 0004](adr/0004-every-merge-automatic-and-undoable.md)): two Contacts
  merge on their own, with a Flag, when they have the same confirmed Contact profile, or the same
  full name (two words or more, case and spacing aside) at the same Company or Agency. That covers
  a Contact known by name only who later turns up with an address, and someone writing from two
  addresses. Never when both have a confirmed Contact profile and the two differ, and never for a
  pair called not the same (a Merge suggestion answered Not the same, or a Merge of the two
  undone). The Contact known first carries on, and the merge follows every rule below as a hand
  merge does. A merge of two Companies or two Agencies that brings two such Contacts to one
  employer merges them too; undoing it leaves the Contact merge, which has its own Flag. A merge
  that an Email's extraction brings about records that Email on the Merge and its Flag.
- **Confirming or pasting another Contact's profile**: This is them or a paste naming a URL that
  is already another Contact's Contact profile merges the two automatically with that profile
  settled. Nothing new is looked up. It never merges on its own when the Contact it was pasted
  for has a different confirmed Contact profile, as both then have one and the two differ, nor
  for two called not the same: then it confirms nothing and nothing is thrown away, and it asks
  "This is already {other Contact}. Merge them?": yes opens the merge with the
  shared profile settled, so the confirm screen asks nothing about it; declining leaves the
  Possible matches. A paste for a Contact merged away since is refused.
- **Rejections** from both sides are combined. With a confirmed profile, Possible matches are
  dropped; without one, both sides' matches are combined, minus the rejected. When the merged
  Contact's name or Company changes, taken from the other where the kept side had none or from a
  Suggested change the Merge left, the search runs again.
- **Briefs**: those built from the profile not picked are deleted everywhere, done and cancelled
  Interviews included. Each proposed or scheduled Interview of the merged Contact gets a fresh brief
  from the kept profile. Where both were on one Interview, only the kept profile's brief stays.
- **Interview folds** (`InterviewDuplicates`): a fold keeps the kept Interview's brief for each
  Contact and takes the other's only for Contacts it lacked, as Prep does. When a fold or a merge
  of Opportunities is undone, the Interview that splits off gets a fresh brief if it is still
  proposed or scheduled.
- **Undoing a Contact merge**, from its Flag or the history, gives the other Contact back their
  addresses, Participants and places on Interviews, and the Contact profile and search the merge
  gave the kept one, and the kept one stops rejecting a URL only the merge rejected. A
  profile thrown away in the merge stays gone. Both Contacts' proposed and scheduled Interviews get
  fresh briefs.
- **Two confirmed profiles that differ**: two Contacts with the same full name at one Company or
  Agency, each with their own confirmed Contact profile, are never merged automatically, as the
  owner has already said they are two people. They get a Merge suggestion instead (ADR 0004), and
  Not the same on it keeps them apart for good.
- **Briefs, Possible matches and searches** after an Automatic merge follow the same rules as after
  a hand merge: the kept profile's briefs are written afresh, Possible matches are dropped or
  combined, and a name or Company the merge changes searches again.

## 9. When the Apify key fails, and catching up

Source: [The Apify key](https://github.com/rclark72/interview-tracker/issues/153).

- **Only the Apify call waits.** The owner can still confirm a Possible match or paste a URL; the
  Contact shows "Waiting for your Apify key" with a link to the key. **Find on LinkedIn** and **Look
  up again** queue the request with the same note rather than greying out. Anything already shown
  stays.
- Warnings sit on what they're about: "Apify key failing" at the top of the profile fold, and on the
  Owner profile in Settings.
- **Catch-up** (`ApifyKeyCatchUpJob`) runs once each time a test passes, not just on save, in this
  order: the Owner profile, then Contact profile lookups that waited, then searches that waited.
  Briefs follow as profiles arrive. "Not found" and "Couldn't reach LinkedIn" are left alone.
- **First key**: once it passes, every Contact who would have been searched on their own had the
  key been there is searched now (section 4's rules). Closed Opportunities and past Interviews are
  skipped, except on an Opportunity at Interviewing. The same happens when a key is added after one was removed.
- **Key removed**: Contact profiles and briefs already kept stay and show. The matching controls
  and Look up again hide, and nothing queues.

## 10. On the Interview

Source: [Where Contact profiles and interviewer briefs show up](https://github.com/rclark72/interview-tracker/issues/151)
(variant A). Wording is the prototype's unless this spec says otherwise.

- **Interviews become wide rows** in the Opportunity page's Interviews panel. Left: the Interview's
  own lines (round, status, kind, time, earlier times, notes). Right: every Contact on it, with
  photo (initials without one), name, their parts (Recruiter, Hiring manager, Interviewer) and one
  status line (their headline once the profile is in). On a phone the right side drops below.
- **Under each person**, once a profile is in: "Brief for this {kind}" folds open, then "LinkedIn
  profile" folded, with **Look up again** and **Not them**. Briefs are open on the next proposed or
  scheduled Interview and folded on the rest. The brief has **Rewrite**.
- **Until a profile is in**, the matching state replaces the two folds for that person: searching,
  Possible matches with their choices, the strangers warning, Find on LinkedIn, the email-only
  paste box, not found, looking up, Couldn't reach LinkedIn, Waiting for your Apify key.
- **Warnings at the top of what they're about**: "LinkedIn says they work at X" and "Apify key
  failing" on the profile; "LLM key failing" and "Writing the brief" in the brief; the Owner
  profile note where common ground would be.
- **No Apify key**: names only, as today, except Contact profiles already kept (section 9).
- **Hiring managers on no Interview**, and anyone else eligible on no Interview (such as a recruiter
  at Interviewing): their matching and "LinkedIn profile" fold sit under their name in the Company
  panel's People list. No brief.
- Agency recruiters on an Interview show as today, with no matching.
- Rows pick up searches, lookups and briefs as they land the same way the Company profile panel
  picks up its lookup today (page refreshes morph in place).

## 11. Demo

Sources: [The Apify key](https://github.com/rclark72/interview-tracker/issues/153),
[What goes in an interviewer brief](https://github.com/rclark72/interview-tracker/issues/150),
[Faking Apify in tests](https://github.com/rclark72/interview-tracker/issues/160).

- Demo Contacts on Interviews (and demo hiring managers) come with invented Contact profiles, in the
  same raw-record shape as Apify's, and demo Interviews with briefs written in advance, all in the
  Demo data (`DemoLoader`). They're not shared with the spec fixtures.
- A demo Owner profile is invented too, so common ground shows (**spec's call**).
- The demo never calls Apify, and never calls the LLM for briefs or web findings. Saving an Apify
  key in the demo runs the free test only; nothing catches up.

## 12. Specs

Source: [Faking Apify in tests](https://github.com/rclark72/interview-tracker/issues/160).

- **WebMock fakes Apify** through `ApifySpecHelpers` in `spec/support/apify.rb`, like
  `LlmSpecHelpers`: `stub_apify_key_test`, `stub_apify_search(records)`,
  `stub_apify_profile(record)`, `stub_apify_failure(...)`, and a check that each run was deleted.
  Model, request and system specs all use it. No fake client object.
- **Error fixtures are hand-written** from Apify's error docs, each with its doc URL in a comment:
  401, 402 for credit, 402 `actor-memory-limit-exceeded`, 429, a run ending `TIMED-OUT`, a run still
  going at the limit, and no network.
- **Four real records become fixtures** in `spec/fixtures/files/apify/`: A's full profile (typical),
  C's full profile (hidden last name), A's search filtered by Company (1 Possible match) and E's
  name-only search (10 strangers). Rarer cases (About filled in, no photo, no current position) are
  made by editing a copy in the spec.
- **`script/scrub_apify_record`** scrubs them first: every key, array length, type and date shape
  kept; every string replaced with invented text except a short allowlist (`employmentType`,
  `workplaceType`, `"Present"`); `moreProfiles` shrunk to two invented stubs. Robert runs it on his
  Mac against `~/interview-tracker-samples/linkedin-profiles/` and reads the output before it's
  committed. A `spec/repo/` check fails on any LinkedIn URL there that isn't a `fixture-` one
  (`linkedin.com/in/fixture-…`, or `/company/fixture-…` and `/school/fixture-…` for the pages a
  record links to), and on any `licdn.com` URL.
- **Briefs and web findings** use hand-written recorded answers in `spec/fixtures/files/llm/`, in
  Anthropic's shape, sources on `example.com`. Content specs run on Anthropic only; one small spec
  per provider checks the stronger model is asked for and the web search is capped at 3.
- **`spec/jobs/demo_network_spec.rb`** adds the Apify jobs (searches, lookups, Owner profile,
  catch-up) and requires zero requests to `api.apify.com`, even with an Apify key saved.

## 13. Build slices

Each slice is one implementation issue, sized for one agent session. "Needs" lists the slices that
must merge first, also wired as GitHub issue dependencies. L1, L2 and L3 can start at once. The
issues carry the detail; this list is the order.

| # | Slice | Covers | Needs |
|---|---|---|---|
| L1 | [Apify key in Settings, and the Apify client](https://github.com/rclark72/interview-tracker/issues/163) | §2, §3 key, `ApifySpecHelpers`, error fixtures | none |
| L2 | [Scrubbed Apify fixtures](https://github.com/rclark72/interview-tracker/issues/164) (Robert runs the script) | §12 script, repo check, four fixtures | none |
| L3 | [Interviews become wide rows](https://github.com/rclark72/interview-tracker/issues/165) | §10 layout only, no LinkedIn yet | none |
| L4 | [Contact profile from a pasted LinkedIn URL](https://github.com/rclark72/interview-tracker/issues/166) | §5, paste in §4, profile fold in §10 | L1, L2, L3 |
| L5 | [Possible matches on the Interview row](https://github.com/rclark72/interview-tracker/issues/167) | §4 search, choices, Company and Agency changes | L4 |
| L6 | [Hiring managers' profiles in the People list](https://github.com/rclark72/interview-tracker/issues/168) | §4 eligibility for hiring managers, §10 People list | L5 |
| L7 | [Owner profile in Settings](https://github.com/rclark72/interview-tracker/issues/169) | §3 Owner profile | L4 |
| L8 | [Web findings about a Contact](https://github.com/rclark72/interview-tracker/issues/170) | §6 | L4 |
| L9 | [Interviewer briefs on the Interview row](https://github.com/rclark72/interview-tracker/issues/171) | §7, brief fold in §10 | L7, L8 |
| L10 | [Apify key failing, waiting and catch-up](https://github.com/rclark72/interview-tracker/issues/172) | §9 | L5, L7 |
| L11 | [Contact profiles through Contact merges and folds](https://github.com/rclark72/interview-tracker/issues/173) | §8 | L5, L9 |
| L12 | [Contact profiles and briefs in the Demo](https://github.com/rclark72/interview-tracker/issues/174) | §11, demo network spec | L9, L10 |
