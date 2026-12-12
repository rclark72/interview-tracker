# Interview tracker

A single-user, locally run Rails app that reads the owner's inboxes, finds interview-related
email and tracks Opportunities. The build follows [docs/release-one-spec.md](docs/release-one-spec.md).

## Getting started

[![Open in GitHub Codespaces](https://github.com/codespaces/badge.svg)](https://codespaces.new/rclark72/interview-tracker?quickstart=1)

The quickest way to run it is the button above: GitHub builds a codespace with Ruby, Redis and the
gems installed, starts the app and opens it in a new browser tab (the first build takes a few
minutes). The app's address is private to your GitHub account unless you share the port. If the
tab doesn't open, find the tracker's address under **Ports**, or in the terminal that runs it. The
encryption keys are kept in `/workspaces/.config`, which survives rebuilding the codespace but not
deleting it. A codespace stops when idle, and nothing is polled while it is stopped; opening it
again starts the app again.

To run it on your own machine instead (macOS or Linux):

```sh
git clone https://github.com/rclark72/interview-tracker.git
cd interview-tracker
bin/setup
```

Then open http://localhost:3000 to set up your tracker; `bin/setup` prints the address once the
app is running. If something is missing, such as the Ruby in `.tool-versions` or Redis 7, it lists
each problem with the command that fixes it on your machine and stops; run it again afterwards.

On an empty tracker, **Try it with demo data** (on the welcome, the blocked Finish and the Finish
setting up banner) loads the Demo instead: a made-up job search at real companies. Nothing syncs,
no Email is extracted, and Test connection, Check this email, Look up again and Add Inbox are not
available. Company logos and profiles are fetched only once their key is saved in Settings. The
people on its Interviews come with invented Contact profiles and Interviewer briefs written in
advance: nothing is looked up on LinkedIn or written by the LLM for them, even with an Apify key
saved, whose test is the only call to Apify. The
demo banner's **Reset demo** loads it again with fresh dates; **Set it up for real** wipes it and
opens the checklist where you left it. Both keep the LLM keys, the Brandfetch client ID, the Apify
key and an Inbox with no mail read. `bin/rails db:seed` starts the same Demo, with its banner, on an empty tracker.

```sh
bin/dev   # starts the app again later: web (PORT, default 3000), Sidekiq and Redis (REDIS_PORT, default 6379)
```

`bin/setup` writes the Active Record encryption keys to
`~/.config/interview-tracker/encryption.env` (mode 600) the first time and never replaces them.
Every checkout reads that file. Back it up: if it is lost, saved passwords and API keys must be
entered again.

`SYNC_SCHEDULE=0` turns the scheduled sync off. It is on by default in the main checkout and off
by default in branch worktrees. The schedule runs inside Sidekiq: once setup has finished it polls
every Inbox at startup (the first poll of an Inbox is its 2-month Backfill), then every 15 minutes.
No mail is read before Start reading my mail, which starts the first Backfill. "Sync now" on Home
polls at once, wherever the app runs, and says so if setup hasn't finished.

## Settings

Open `/settings` to save each Inbox's address and app password, test the connection, save an API
key per LLM provider with the model in use (each key is tested when saved: one tiny call and one web
search, with the fix named if it fails; Test again retries it), and set each Stage's Quiet period in days (Applied 30,
Screening 14, Interviewing 14, Offer 10 by default). Pick the time zone every date and time is shown
in there too (Eastern by default). Saved secrets are never shown again, only replaced. Until setup
finishes, a banner on every page counts the checklist's steps left and resumes it; no mail is read
until Start reading my mail. Then a banner shows the first Backfill's progress, another asks for an
LLM key while none is saved, another says when no Inbox has an app password, and another names any
Inbox whose login was refused: it is not read again until a new password is saved or Test
connection succeeds.

Each Company gets a Company profile looked up from the web when it is first seen: what it does,
size, funding, links and its homepage's brand colour, from the LLM in use with web search (at most
5 searches a lookup on Anthropic and OpenAI). Companies that existed before are looked up once when Sidekiq
starts with the sync schedule on. Logos need a free Brandfetch client ID, saved in Settings; without
one, Companies show their initials. See [ADR 0001](docs/adr/0001-company-profiles-from-the-web.md).
Two Companies whose Company profiles give the same website or LinkedIn page, or where one's website
is one of the other's email domains, are merged automatically with a Flag, along with any
Opportunities that merge leaves surely the same, each with its own Flag; a Company profile Flagged as
possibly the wrong company merges nothing until it is confirmed. A Company merge made by hand, or by renaming one
Company to another's name, brings those Opportunities along the same way. Undoing the Company merge undoes those Opportunity merges too
([ADR 0004](docs/adr/0004-every-merge-automatic-and-undoable.md)).

Contact profiles come from LinkedIn through Apify, on the owner's own Apify key saved in Settings.
Saving it tests it for free (the account and this month's credit left), and Settings shows it
working or failing beside the field; Test again retries it. With a key, each person at a Company on
a proposed or scheduled Interview, with the hiring manager part on an open Opportunity, or taking
part in an Opportunity at Interviewing (scheduled Interview or not), is searched for on LinkedIn on
their own when they have a full name and the Company's Company profile has a LinkedIn page: when
they are put on the Interview, given the hiring manager part or any part at Interviewing, their
Opportunity reaches Interviewing, the
Company profile finds its page (even after a search by name only), or their name or Company changes
(which drops the old Possible matches first; a Company merge doesn't). Anyone else gets Find on
LinkedIn, the same search, by name only when the Company has no LinkedIn page, whose results may
then be strangers; someone known only by email address gets only the paste box. The Interview
row (or, for someone on no Interview, the Company panel's People list, with no brief)
shows the Possible matches with This is them and None of these, which marks them not found with
Search again; a rejected URL is never offered for that person again. This is them, or "Paste their
LinkedIn URL", looks up their profile in the background, deletes the Apify run once copied, and
shows it folded under them as "LinkedIn profile", with Look up again and Not them. Once a Contact
profile arrives, the stronger model of the LLM provider in use (Claude Sonnet 5.5, GPT-6.2 Sol or
Gemini 3.6 Flash, on the same key) searches the web for their professional work, at most 3
searches, and keeps each finding whose source names both them and their Company, for the
Interviewer briefs. Look up again replaces the findings; a key that can't search finds nothing,
and while the LLM key is failing the findings wait for it. Then the same model writes an Interviewer
brief for each proposed or scheduled Interview they are on (and for one they are put on later):
who they are, common ground with the Owner profile, what they are likely to probe (screening
topics for a recruiter) and openers, linking each bullet based on a web finding to its source. It
shows as "Brief for this {kind}" above the "LinkedIn profile" fold, open on the next proposed or
scheduled Interview, with Rewrite. Looking up the Contact profile or the Owner profile again,
pasting another LinkedIn URL, or clearing the Owner profile rewrites the briefs of proposed and
scheduled Interviews; done and cancelled ones keep theirs, with no Rewrite, and Not them deletes
them all. While the LLM key is failing they wait for it. A LinkedIn URL that is already another
person's Contact profile merges the two automatically with that profile settled, leaving a Flag to
undo it; for two once called not the same, or when the person it is for already has a different
confirmed Contact profile, it confirms nothing and asks "This is already {other Contact}. Merge
them?", and Merge them opens the Contact merge with that profile settled. Two
Contacts with the same full name at one Company or Agency merge automatically too, unless each has
a different confirmed Contact profile, when they get a Merge suggestion. In a Contact merge where both have a
different confirmed Contact profile, the confirm screen asks which is theirs (the kept side's by
default); otherwise the confirmed one is kept, or the kept side's. The one not kept is deleted,
with its briefs, and remembered as not them. Rejected URLs are combined, Possible matches are
dropped once a confirmed profile is kept (combined otherwise), a name or Company that changes
(filled in from the other, or a Suggested change from the Merge that is used) searches again, and the kept profile writes fresh briefs for proposed and scheduled Interviews. An
Interview fold keeps the kept Interview's brief per person and takes the other's where it has
none; undoing a fold or a merge of Opportunities writes fresh briefs for the Interview that splits off
while it is proposed or scheduled. Undoing a Contact merge gives the other Contact back the Contact
profile the merge gave the kept one (one thrown away stays gone) and writes fresh briefs for both. Next to the key, "Your LinkedIn URL"
looks up the Owner profile the same way (with no web search); Settings shows its photo, name,
headline and when it was looked up, with Look up again, and saving the field blank deletes it.
While the key is failing, only the Apify calls wait: a confirm, a paste, Find on LinkedIn and Look
up again still count and say "Waiting for your Apify key", and the profile fold says "Apify key
failing". Each test that passes catches up, the Owner profile first, then the lookups, then the
searches that waited; a first key (or one added after the last was removed) also searches everyone
who would have been searched on their own, skipping closed Opportunities and past Interviews.
Without a key, the Owner profile and finding people stay hidden; once a key is removed, Contact
profiles already in still show, with their briefs, without Look up again. See [ADR 0003](docs/adr/0003-contact-profiles-from-linkedin-through-apify.md) and
[the spec](docs/contact-profiles-spec.md).

After every poll, an Opportunity whose Quiet period has run out moves to Ghosted with a Flag on the
Review list, once every Email from before that moment has been extracted. There is no Flag when the
period ran out on or before the moment the first Inbox to finish its 2-month backfill finished it
(an Inbox added later doesn't change that moment), or while no Inbox has finished one: those
Opportunities went quiet in old mail. An old Reply owed or Deadline that the backfill closes as Not
needed doesn't restart the Quiet period.

## Branch environments

Each branch can run beside the main checkout with its own worktree, database, Redis and URL, so
there is no need to stop the server to switch branches.

```sh
bin/branch up my-branch       # serves https://my-branch.localhost; Ctrl-C stops it
bin/branch reseed my-branch   # replaces its database with a fresh copy of main's (stop it first)
bin/branch down my-branch     # stops it and removes its worktree, ports and Caddy site
```

`up` creates the worktree in `../interview-tracker-wt/<name>` (checking out the branch, or
creating it from the main checkout's HEAD), copies main's `storage/development.sqlite3` with
`VACUUM INTO`, runs `bin/rails db:prepare`, picks a free web port and Redis port (from 3100, in
steps of 10), writes them to the worktree's `.env`, adds a Caddy site and starts web, Sidekiq and
a private Redis with foreman. Branch names with slashes or capitals become hostname-safe:
`feature/Sync-Now` is served at `feature-sync-now.localhost`.

`down` refuses to remove a worktree with uncommitted changes; `down --force` discards them. It
keeps the git branch. Run `bin/branch` from any checkout; it always works relative to the main one.

### Worktrees made some other way

A worktree that `bin/branch` did not make, such as Claude Code's (`claude --worktree`, kept in
`.claude/worktrees/`) or a plain `git worktree add`, gets the same setup the first time you run
`bin/dev` or `bin/setup` in it: both hand over to `bin/branch up` there, which names the
environment after the worktree's branch, copies main's database if the worktree has none yet,
and picks its own ports. Without a name, `bin/branch up`, `reseed` and `down` act on the
worktree you are in; `down` then stops it and frees its ports and Caddy site but leaves the
worktree for whatever made it to remove. Claude Code copies the gitignored files that
`.worktreeinclude` lists into its worktrees.

Inbox polling stays off in every linked worktree, so only main syncs on a schedule. "Sync now" in a branch
writes only to that branch's database.

### One-time setup for HTTPS URLs (macOS)

```sh
brew install caddy redis
caddy trust     # adds Caddy's local CA to the system trust store; asks for your password
```

`bin/branch` keeps its Caddy files in `~/.config/interview-tracker/`: a `Caddyfile` that imports
`caddy/*.caddy`, one site per branch. It reloads Caddy on every `up` and `down`, and starts Caddy
with that `Caddyfile` if it is not running. If you already run Caddy for other sites, add an
`import /Users/<you>/.config/interview-tracker/caddy/*.caddy` line (an absolute path) to your own
Caddyfile and set `CADDYFILE` to its path.

Without Caddy, `http://<name>.localhost:<port>` still works; `up` prints the port. Safari
resolves `*.localhost` only from macOS 26, so on older macOS use Chrome or Firefox.

## Replaying the sample set

`bin/rails replay` runs the app's own prefilter, preparation, extraction and applying code over
the labelled samples the [sample fetcher](tools/sample_fetcher/README.md) saved in `SAMPLES_DIR`
(default `~/interview-tracker-samples`, refused if inside a git repository). It reads the model
in use and the LLM keys from the checkout's database, then feeds the samples in date order into
an empty throwaway database, so the real one is never written. Each Email goes through the same
processing as in the app (`EmailProcessing`): incoming mail the prefilter passes gets the main
call, and the owner's own sent mail gets the narrow sent-mail call when it may close an open
Deadline. Time is the samples' own: before each sample, and once after the last, the Follow-up
rules and the Quiet period run as of that sample's date, so Follow-ups close and Opportunities
go Ghosted as they would have. The samples count as mail arriving after the first backfill.

- `--model MODEL` uses another of the app's models for this run.
- `--fresh` calls the LLM for every Email. Otherwise an answer saved by an earlier run is reused
  when the model, prompt version and prepared text are unchanged, and for a sent-mail call the
  Opportunity and open Deadlines it was given too, so re-scoring costs nothing.
- `--since RUN` lists changes against that saved run (its id, or the start of one) instead of
  the previous run.

Each run is saved under `SAMPLES_DIR/replay-runs/`: a JSON file with the model, prompt version,
every raw answer, tokens and time, and the Markdown report beside it. The report is also
printed. At the top it lists the Emails whose result changed since the earlier run, then the
counts: LLM calls (new, reused, failed, and how many were sent-mail calls), tokens, cost from the app's price table, interview
Emails caught and missed, Lookalikes stopped and passed, LLM errors, and the company, Role and
Stage scores. Missed interview Emails, passed Lookalikes and LLM errors are listed in that
order, then extraction misses, labelled threads that split across Opportunities, the
Opportunities made (Stage changes, Participants, Interviews and Follow-ups shown, not scored),
and every Email, with `cut`
marking one cut to length before the LLM saw it.

Every full run also replays the synthetic Emails committed in
[`replay/synthetic/`](replay/synthetic/README.md): eleven made-up, labelled Emails covering blunt,
vague and ATS rejections, an agency saying the role is filled, an offer, a compensation call, a
reference request and the owner withdrawing (modelled as the recruiter's reply confirming it, as
the owner's own sent mail only gets the sent-mail call, which can close Deadlines but not move a
Stage). They are replayed from their own empty database, so
they never become candidates for the samples' Emails, and reported after the samples under
"Synthetic Emails" with their own counts and scores and every section title prefixed "Synthetic:".
Their answers are saved and reused like the samples', and their lines in the saved run are marked
`"synthetic": true` and named `synthetic/<file>`. They are written to a made-up owner,
`alex@candidate.example`, and contain no real mail.

Known limits: a reused answer names Opportunities by the ids of the run that saved it; if earlier Emails now
make different Opportunities, it can match the wrong one, so use `--fresh` after changing how
Opportunities are made.

`bin/rails replay --prefilter-only` runs only the prefilter rules. It makes no LLM call and
writes nothing. An earlier labelled interview Email's sender and thread count as known, standing
in for the Contacts and links extraction would have made. Its report lists interview Emails
stopped first, then Lookalikes that passed, a count per rule, and every Email with the rule that
decided it. It exits 1 if any interview Email is stopped.

In both, the owner's own sent mail skips the rules and the LLM, as in the app; it is recognised
by the checkout's Inbox addresses, or by `GMAIL_ADDRESS` and `FASTMAIL_ADDRESS`.

## Specs

```sh
bundle exec rspec
```

Specs need no network (WebMock blocks it) and no Redis (Sidekiq runs in fake mode), and use
fixed test-only encryption keys.

System specs (`spec/system`) drive headless Chrome through Cuprite, so they need Chrome or
Chromium installed but no chromedriver. Set `BROWSER_PATH` if Chrome isn't found on its own,
and `HEADFUL=1` to watch them run.

`tools/sample_fetcher` is a separate tool with its own Gemfile; see its README.
