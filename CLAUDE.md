# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A single-user, locally run Rails 8.1 app (Ruby 3.3, SQLite, Sidekiq + Redis, Hotwire with
importmap) that reads the owner's inboxes over IMAP, asks an LLM what each interview-related email
says, and tracks **Opportunities**. Behaviour is specified in `docs/release-one-spec.md`,
`docs/onboarding-spec.md` and `docs/contact-profiles-spec.md`; decisions in `docs/adr/`. Code
comments cite spec sections ("spec section 9") — read the cited section before changing behaviour.

## Commands

```sh
bin/setup                    # first-time setup; checks prerequisites, writes encryption keys, starts the app
bin/dev                      # web (PORT, default 3000), Sidekiq and Redis via foreman
bin/ci                       # everything CI runs: setup, rspec, rubocop, bundler-audit, importmap audit, brakeman

bundle exec rspec                                   # all specs
bundle exec rspec spec/services/prefilter_spec.rb   # one file
bundle exec rspec spec/services/prefilter_spec.rb:42  # one example
bin/rubocop                                         # rubocop-rails-omakase style
bin/brakeman --quiet --no-pager --exit-on-warn --exit-on-error

bin/rails replay                  # replay the labelled sample set through the real pipeline (see README)
bin/rails replay --prefilter-only # prefilter rules only, no LLM; exits 1 if an interview Email is stopped
bin/branch up|reseed|down [NAME] # per-branch worktree with its own DB, Redis, ports and Caddy URL;
                                  # no NAME = the linked worktree you're in (bin/dev does this there)
```

Specs need no network and no Redis: WebMock blocks every HTTP call (even localhost), Sidekiq runs
in fake mode, and `FakeImap` stands in through `Imap::Session.connect`. System specs
(`spec/system`) use Cuprite and need Chrome/Chromium (`BROWSER_PATH` to point at it, `HEADFUL=1`
to watch). `tools/sample_fetcher` is a separate tool with its own Gemfile.

## Rules that review enforces (from CODING_STANDARDS.md)

- **Use the Glossary.** Copy and comments use the terms in `GLOSSARY.md`, capitalised as written
  there (an **Inbox**, a **Backfill**, the **Demo**, a **Stage**, a **Round**). Each term lists
  _Avoid_ words — e.g. never "application" for an Opportunity, "account" for an Inbox, "step"
  for a Stage. `spec/repo/glossary_copy_spec.rb` catches some; review catches the rest. Strings a
  spec in `docs/` quotes word for word stay as quoted.
- **Specs** assert outcomes (status, record, job queued), not copy; one request spec per feature
  checks exact text and links. System specs are long single-journey examples, one per journey the
  feature's spec names. A provider error fixture is hand-written from that provider's error docs
  with the doc URL beside it; shared fixtures live in `spec/support/` (Anthropic's in
  `LlmSpecHelpers`).
- **Docs travel with code.** Code that contradicts an ADR amends the ADR in the same PR or cites
  it with a reason. Behaviour described in `README.md` or a comment is updated in the same PR. A
  doc that a comment names must exist (`spec/repo/doc_references_spec.rb`).
- **Migrations** are created with `bin/rails generate migration` (real timestamps;
  `spec/repo/migration_versions_spec.rb`).
- `spec/repo/` holds these scripted checks; a failure there is a review finding.

## Architecture

### The mail pipeline

`SyncInboxesJob` (every 15 min inside Sidekiq via `lib/sync_schedule.rb`, or "Sync now") drives
everything:

1. **`InboxPoll`** per Inbox, one IMAP login: `InboxSync` stores **headers only** (UID cursor per
   mailbox in `MailboxCursor`; the first poll is the 2-month **Backfill**), then `Prefilter`
   decides each incoming Email (pass/stop rules in order; a stopped one becomes a Filtered email
   and keeps no body), then `EmailSources` fetches bodies only for what needs them.
2. **`EmailProcessing#tick`**: Interviews whose time passed become done, then Follow-up rules
   (`FollowUpSweep`), then the Quiet period (`StageChanges.sweep_quiet_periods!`: Ghosted with a **Flag**).
3. Extraction is queued (`ExtractUnprocessedEmailsJob` / `ExtractEmailJob`) →
   **`EmailProcessing#process`**: incoming mail gets the main call (`ExtractionCall` →
   `LlmClient`, prompt and JSON Schema in `app/services/extraction/`, candidate Opportunities from
   `Extraction::Candidates`); the owner's sent mail gets only the narrow sent-mail call
   (`SentMailDeadlines`), which can close Deadlines but never move a Stage.
4. **`ExtractionApplier`** (+ `extraction_applier/people|interviews|follow_ups.rb`) turns the
   answer into records. Changes apply immediately; uncertain or consequential ones raise a `Flag`
   the owner confirms or undoes from the Review list. Filled fields never overwrite: a field with
   a value, or a `LockedField` (owner-edited), gets a `SuggestedChange` instead. Stages only move
   forward (or to Rejected/Withdrawn). Duplicates become an Automatic merge (`AutomaticMerge`,
   `AutomaticCompanyMerge`, `AutomaticContactMerge`; ADR 0004), each undoable from its Flag, or a
   `MergeSuggestion`.

`EmailProcessing` is the single path shared by the jobs and by Replay (`app/services/replay*`,
`lib/commands/replay`), so a replay runs exactly what the app runs. When changing extraction,
**bump `Extraction::Prompt::VERSION`** whenever the instructions or input layout change — Replay
and "waiting" status key cached answers on model + prompt version.

### LLM, keys and gates

- `LlmClient` is the only place that talks to an LLM (via `ruby_llm`); provider and model come
  from `Setting` at call time (`Setting::LLM_MODELS` holds models and prices). Failures are
  classified (`LlmClient::Failed::KINDS`); key failures mark the key failing via `LlmKey`, and
  Emails wait (not counted against `MAX_FAILURES`) until it works again (`LlmKeyCatchUpJob`).
- `KeyStatus` is the one module for "may this key be used, and what waits when it can't", with
  two adapters: `LlmKey` and `ApifyKey`. Callers ask by purpose (`refusal`, `allows?`) and make
  key-using calls through `use(purpose, hold_back:)`, never by reading the status columns.
- `LinkedinLookup` is the one place that says whether someone may go to Apify now: it puts
  together the Apify key, the Demo, who is eligible (section 4) and the rule that Agency
  recruiters are never looked up. Profiles and searches queue (`queue`) and run (`run`) through it.
- `Setting.current` is the single settings row (encrypted keys, model, Quiet periods, time zone,
  setup progress in `Setting::SetupProgress`). Nothing reads mail until setup finishes
  (`Setting#reads_mail?`, `Inbox.to_poll`).
- **`Demo`** gates everything that would touch real mail (`Demo.allows?`): jobs check it,
  controllers refuse via `not_available_in_demo`, views use `ApplicationHelper#outside_demo`.
  New features that reach the network or the Inboxes must respect it.
- Company profiles: `CompanyProfileLookup` via the LLM's web search plus `Brandfetch` logos (ADR
  0001). Contact profiles: LinkedIn through `ApifyClient` on the owner's Apify key (ADR 0003).

### Domain layout

Rich domain objects live in `app/models` even when not tables (`StageBoard`, `ReviewList`,
`OpportunityTimeline`, `QuietPeriod`, `InterviewDuplicates`, `WeekStrip`…); integrations and
multi-step workflows live in `app/services`. Services take injectable collaborators (e.g.
`connect:`, `calls:`, `today:`) for specs. Comments at the top of each class explain intent and
cite the spec — keep them accurate.

### Dev environment details

- Active Record encryption keys live outside the repo in
  `~/.config/interview-tracker/encryption.env`, shared by every checkout (`lib/encryption_keys_file.rb`).
- `SYNC_SCHEDULE` defaults on in the main checkout and off in every linked worktree
  (`BranchWorktree.linked?`), so only one checkout polls the Inboxes.
- In any linked worktree (Claude Code's included) start the app with `bin/dev`, never
  `foreman` directly: it runs `bin/branch up`, which gives the worktree its own ports, Redis
  and a copy of main's database instead of sharing main's 3000/6379.
- Before leaving or removing a worktree you ran the app in, run `bin/branch down` there (no
  name). It stops the app and frees its ports and Caddy site; the worktree itself is left for
  Claude Code to remove.
- `bin/rails db:seed` loads the Demo on an empty tracker.
