# Easy onboarding: spec

The build-ready spec for onboarding a newcomer who clones this repo and becomes the **owner** of
their own local copy, assembled from every decision on
[Map: Easy onboarding for newcomers](https://github.com/rclark72/interview-tracker/issues/103).
Each section links the ticket that holds the full reasoning. Domain terms are defined in
[GLOSSARY.md](../GLOSSARY.md); the person onboarding is the owner, never a "user". It builds on
[release one](release-one-spec.md): Settings, the setup banner, `db/seeds.rb` and `bin/setup`
already exist.

Two throwaway branches hold material this spec points at. They are never merged; copy from them.

- Prototype and its wording: [`claude/project-thread-3qgtab` at 9f8e53f](https://github.com/rclark72/interview-tracker/tree/9f8e53fe834a5d406871b46a55d11928122d1378),
  `app/views/prototype/first_runs/` (variant B) and `Prototype::FirstRunsController`
  (`LLM_HELP`, `INBOX_HELP`). Screenshots are in the project's `first-run-prototype` folder.
- Research with deep links and sources: [`claude/project-thread-aqmnwy` at 9be34e4](https://github.com/rclark72/interview-tracker/tree/9be34e445d122c016d68ee9238f144df06e51069/docs/research),
  `onboarding-keys.md` and `onboarding-prerequisites.md`.

## 1. What this is

- Still one owner, still local. A newcomer runs their own copy. macOS and Linux only.
- `bin/setup` only gets the app running, then points at the browser.
- In the browser, first run offers **Set it up for real** or **Try it with demo data**. Setting up
  is one checklist page that walks through each key with where-to-find-it help and tests each one.
- Settings stays the place to change things later.

Out of scope: multiple owners, sign-up or hosting; Caddy and branch environments (developer-only,
unchanged); screenshots in key help; Windows.

## 2. `bin/setup` checks prerequisites

Source: [Checking prerequisites in bin/setup](https://github.com/rclark72/interview-tracker/issues/105).

- A small POSIX `sh` preflight runs first, because a Ruby-shebang script can't report a missing
  Ruby. With no `ruby` on `PATH` it prints the install hint below and exits non-zero; otherwise it
  hands over to the Ruby part.
- The Ruby part runs a `Preflight` class in `lib/` (command runner and environment injected, like
  `DevBranch`) before anything else, and stops with every problem listed at once:
  - **Ruby**: `RUBY_VERSION` must equal `.tool-versions` exactly, and `psych`, `openssl` and `zlib`
    must load. The hint matches the version manager found: `mise install`,
    `asdf install ruby 3.3.14`, `rbenv install 3.3.14 && rbenv local 3.3.14`, or
    `ruby-install ruby 3.3.14` plus a `.ruby-version` for chruby. rbenv and chruby don't read
    `.tool-versions`, so their hint selects the version too. No manager found: recommend mise. Add
    "open a new shell afterwards" when the manager's shell hook isn't active.
  - **Redis**: `redis-server` and `redis-cli` on `PATH`, version 7.0 or later (Sidekiq 8 needs it;
    Ubuntu 22.04 ships 6.0.16), and nothing already answering on `REDIS_PORT` (Debian and Ubuntu
    start a system Redis on 6379). Hints: macOS `brew install redis`; Debian/Ubuntu
    `sudo apt install redis-server && sudo systemctl disable --now redis-server` (22.04: Redis's own
    APT repository); Fedora 41+ `sudo dnf install valkey valkey-compat-redis`, which the check
    accepts as Redis.
  - **C compiler and `make`**, needed by twelve gems at `bundle install`. macOS hint:
    `xcode-select --install`.
  - **Port 3000** (or `PORT`) free.
- SQLite needs no check: the locked sqlite3 gems have it built in.
- After the server starts, the last line is the browser address: "Open http://localhost:3000 to
  set up your tracker."
- The README's getting-started section becomes: clone, `bin/setup`, open the browser.

## 3. When first run shows

Sources: [Demo data](https://github.com/rclark72/interview-tracker/issues/106),
[Dead ends](https://github.com/rclark72/interview-tracker/issues/110),
[First-run walkthrough screens](https://github.com/rclark72/interview-tracker/issues/108).

- Settings records setup progress: each step's state (not yet, done, skipped), the step the owner
  is on, when setup finished, and whether the demo is loaded.
- **Empty tracker**: no Opportunities and no Inbox with mail read. An Inbox with a saved password
  and no mail read still counts as empty.
- Any page redirects to the welcome when setup hasn't finished, the demo isn't loaded and the
  tracker is empty. Settings is exempt so the owner can always reach it.
- A migration marks setup finished on any database that already has an Email, so existing owners
  never see first run.

## 4. The checklist

Source: [First-run walkthrough screens](https://github.com/rclark72/interview-tracker/issues/108)
(variant B, Checklist) and [Walkthrough copy, step by step](https://github.com/rclark72/interview-tracker/issues/113).
Wording is the prototype's unless this section says otherwise.

**Welcome** (before setup starts): one page, "Set up your tracker".
- "This tracker reads your job-search mail and keeps every Opportunity, Interview and Follow-up on
  one board, on this computer. Setting it up takes about 10 minutes."
- "You'll need an app password for your mail and an LLM key with about $5 of prepaid credit."
- The six steps as a dimmed preview, then **Set it up for real** (primary) · or · **Try it with demo
  data**, with "A made-up job search at real companies. Nothing reads your mail."

**Layout**
- Six steps in order: Time zone, Your mail and what it costs, LLM key, First Inbox, Company logos,
  Finish. Header: "N of 5 done" and **Finish later**.
- Done steps fold to one line with a check, a summary ("Anthropic key works",
  "jordan.lee@gmail.com connected") and **Change**. Skipped steps fold with a Skipped pill and
  **Set up**. Later steps are dimmed. The open step is expanded with a strong border.
- The open step: its purpose line (prototype `_intro.html.erb`), then **"Where do I find this?"**
  open by default above the fields, then the fields, then the test result. Back, Skip for now (LLM
  key and Company logos only) and Continue at the bottom.
- Saved keys and passwords show as saved, never shown again, as in Settings.

**Steps**
- **Time zone**: preselected from the browser, saved on Continue.
- **Your mail and what it costs**: the prototype's three facts (mail is only read; the filter on
  this computer sets aside about 4 in 10 emails; the rest go to the chosen LLM, which sees them),
  the Brandfetch line, then a table captioned "What reading two months of mail cost on a real inbox
  of 2,500 emails": Claude Haiku 5.5 or GPT-6 Luna **about $1.60**; Gemini Flash-Lite **about $3**;
  after that **about 40¢ per 1,000 new emails, plus about 2¢ per new Company**. "Got it" marks it
  done. These figures are measured, not computed
  ([first Backfill](https://github.com/rclark72/interview-tracker/issues/107),
  [Company profile lookups](https://github.com/rclark72/interview-tracker/issues/112)); a comment
  beside the copy cites both.
- **LLM key**: provider choices, each showing its model and two-month cost: Anthropic, Claude Haiku
  5.5, about $1.60; OpenAI, GPT-6 Luna, about $1.60; Gemini, Gemini 3.5 Flash-Lite, about $3.
  Choosing one sets the model in use; Settings keeps the full model picker. Then the key field and
  **Save and test** (section 5).
- **First Inbox**: provider choices from `Inbox::PROVIDERS`, then the provider's warning before the
  fields (section 5), then address and app password (plus server fields for Other), then **Save and
  test**.
- **Company logos**: the Brandfetch client ID and **Save and test**.
- **Finish**: section 6.

**"Where do I find this?"** Short numbered steps with deep links to the provider's own pages, no
screenshots.
- Anthropic, OpenAI, Gemini, Gmail, Fastmail and Brandfetch: the prototype's `LLM_HELP` and
  `INBOX_HELP`.
- Yahoo: "Turn on 2-Step Verification, then open Account Security, External connections, Create
  app password." Link `login.yahoo.com/account/security`; note to use a browser that has been
  signed in for a few days, not Incognito.
- AOL: the same flow on AOL's Account Security page.
- iCloud: "Turn on two-factor authentication, then at account.apple.com open Sign-In and Security,
  App-Specific Passwords."
- Zoho: "Turn on IMAP access in Zoho Mail settings; with two-factor on, create an
  Application-Specific Password in Zoho Accounts, Security."
- Other: the existing note, "Use the server, port and app password your mail provider gives for
  IMAP."
- Gemini adds one line: on the free tier Google may use and have reviewers read the emails sent
  through the key; billing stops that.
- The help links in #113 and the research doc are the sources; keep them in a comment beside the
  copy.

## 5. Key tests

Source: [Dead ends](https://github.com/rclark72/interview-tracker/issues/110), copy from
[#113](https://github.com/rclark72/interview-tracker/issues/113).

- Saving an LLM key, an Inbox password or a Brandfetch client ID runs its test straight away, in
  the checklist and in Settings alike. **Test again** stays. A key that fails is still saved.
- Results show below the fields: green (works), amber (works for mail but can't search; rate
  limited), pink (wrong key, no credits, login refused, Brandfetch rejected). Every failure names
  the fix with a deep link and ends "Saved anyway, so you can Test again without pasting it."

**LLM key test**: one tiny structured call to the chosen model through the extraction path, plus
one call with a single web search, reported separately. Outcomes:
- Works.
- Works but can't search, because of billing (for example a free Gemini key): amber, "Works for
  reading your mail. Company profiles need billing on this key." For Gemini it adds "On the free
  tier, Google may use these emails to improve its products, and its reviewers may read them. Turn
  on billing to stop that." Never blocks setup.
- Search failed for another reason: amber, "Works for reading your mail. The web search test
  failed ({reason}); Company profiles will retry later."
- Wrong key (401).
- No credits: Anthropic 402 `billing_error`; OpenAI 429 `credit_balance_exhausted`. Never shown as
  a rate limit.
- Rate limited (any other 429): amber.
- No network: "Couldn't reach {provider}. Check this computer is online, then Test again."

**Inbox test** (the existing Test connection, now also run on save):
- Before the fields: Gmail warns that work and school Google accounts often block app passwords,
  more strongly when the address isn't @gmail.com; it also says accounts with security-key-only
  2-Step Verification or Advanced Protection have no App passwords page and need another Inbox.
  Fastmail warns Basic plans have no IMAP.
- A refusal names the likely cause per provider: Gmail ("ask your Google admin" for Workspace),
  Fastmail ("Basic plans can't do this, upgrade or use another Inbox"), any other: "{Provider}
  refused the login. Check you pasted an app password, not your usual password." The raw server
  message stays below in small type. No network gets its own result.

**Brandfetch test**: fetch one known logo with the client ID and read `x-bf-error`. "Logos work" or
"Brandfetch rejected this client ID ({reason})".

## 6. Finishing and banners

Sources: [#108](https://github.com/rclark72/interview-tracker/issues/108),
[#110](https://github.com/rclark72/interview-tracker/issues/110),
[#113](https://github.com/rclark72/interview-tracker/issues/113).

- **Finish** has no summary of its own; the checklist above already shows each step.
- With a connected Inbox: "Finishing starts reading the last two months of {address}. It takes a
  few minutes, and you can use the tracker while it runs." With the LLM key skipped it adds
  "Without an LLM key your mail is read, but Emails wait until you add one." **Start reading my
  mail** marks setup finished, starts the Backfill and opens the tracker.
- Without one: "**Finishing needs one connected Inbox.** Without one there's nothing to read." Then
  Add a different Inbox (reopens the First Inbox step), Finish later, and Try it with demo data
  meanwhile, with "Saved keys and passwords are kept either way."
- **Finish later** opens the tracker. The banner replaces today's "Finish setting up: {gaps}. Go to
  Settings" (`layouts/_banners.html.erb`): "**Finish setting up:** {N} of 6 steps left (next:
  {step}). **Resume** or **try it with demo data**." Resume opens the checklist at that step.
- **Backfill banner** while the first Backfill runs: "**Reading the last two months of
  {address}…** {n} of about {total} emails. Opportunities appear on the board as they're found."
  With no LLM key saved it adds "**Add an LLM key to start reading your mail.** Emails wait until
  then. Add a key", which stays after the Backfill until a key is saved.
- Quiet periods keep their defaults; they are not a step.

## 7. The LLM key after setup

Source: [Dead ends](https://github.com/rclark72/interview-tracker/issues/110).

- The LLM key in use has a status like an Inbox: working or failing. The first extraction or
  Company profile lookup that fails as wrong key or no credits marks it failing. Rate limits and
  network errors don't count.
- While failing: a banner shows the same fix text as the test, and extraction pauses (Emails wait
  as unprocessed) until a key is saved or Test passes.
- When it passes again: unprocessed Emails are extracted, and lookups that failed because of the
  key are retried ("nothing reliable was found" is left alone). Once search passes, every Company
  without a profile is looked up.
- While the key in use is known not to search, lookups are skipped and the Company shows "Company
  profile needs billing on your Gemini key" with a link to the key, no Flag.

## 8. Demo

Source: [Demo data and keeping it apart from real data](https://github.com/rclark72/interview-tracker/issues/106);
**Demo** is in the glossary.

**Loader**
- One demo loader serves "Try it with demo data" and `bin/rails db:seed`. Today's `db/seeds.rb`
  moves into it, and `db/seeds.rb` just calls it.
- Companies become real, well-known companies at their real email domains. Every Contact, Email,
  Opportunity and Agency stays invented (Agencies keep `.example` domains; Contacts are made-up
  names at the real domains).
- Added to today's seeds: stored bodies for every incoming and sent Email; one Flag from an Email,
  one move to Ghosted, one Automatic merge of two Opportunities (with the Suggested change it
  left); an Automatic merge of two Companies (the owner renamed one to the other's name) and one
  of two Contacts (a Contact known by name only who then wrote from an address), each waiting on
  the Review list; a Suggested change on a Locked field; a Merge suggestion; Follow-ups of every
  kind, one overdue; a handful of Filtered emails; one Company known only by name, revealed by an
  Agency.
- No stored Company profiles. Time zone from the browser. The one made-up Fastmail Inbox shows as
  connected. Dates are relative to when the demo was loaded.

**Running**
- Offered only on an empty tracker: from the welcome, and from the blocked Finish and Finish later
  banner. Loading it marks Settings as demo.
- A demo banner on every page, in place of the setup banner, never dismissable: "Demo: made-up
  data, nothing syncs", with **Reset demo** and **Set it up for real**.
- Sync, extraction and Send on never run. Test connection, Send on, Look up again and Add Inbox
  show "Not available in demo". Everything local works.
- Settings stays open. Brandfetch logos and Company profile lookups run only once their key is
  saved; saving the LLM key looks up every demo Company once. With no keys, nothing leaves the
  machine and Companies show initials.
- An Inbox with a saved password and no mail read, left from an unfinished setup, is hidden while
  the demo runs.

**Leaving**
- **Reset demo**: one confirm, wipes and reloads the demo with fresh dates.
- **Set it up for real**: one confirm, wipes all demo data and resets Settings to defaults, then
  opens the checklist at the step the owner left (the first step if they never started).
- Both keep the LLM keys, the Brandfetch client ID and an Inbox with no mail read; the checklist
  shows them as saved.

## 9. Specs

Decided with the owner on 2026-12-08 ([#114](https://github.com/rclark72/interview-tracker/issues/114)).
Existing conventions hold: WebMock blocks the network, `FakeImap` stands in through
`Imap::Session.connect`, and system specs are long single-journey examples.

**System specs: three journeys, no more**
- Real setup: welcome, time zone, LLM key passes, Gmail Inbox connects, Brandfetch skipped,
  Start reading my mail, then the Backfill banner.
- Blocked Finish: the Inbox is refused, Finish shows its blocked state, Finish later, the banner
  reads "N of 6 steps left", and Resume reopens the checklist at the right step.
- Demo: Try it with demo data, the demo banner on the board, Reset demo with fresh dates, then Set
  it up for real, which opens the checklist showing the saved LLM key as saved.
- System specs only need the "works" responses; every failure is covered below.

**Key tests**
- LLM: one table-driven service spec per provider (Anthropic, OpenAI, Gemini). WebMock returns a
  status and body for each outcome: works, can't search, wrong key, no credits, rate limited; no
  network is `to_timeout` or `to_raise(SocketError)`. The spec asserts the outcome, not the copy.
- Error fixtures are hand-written from each provider's error docs, with the doc URL in a comment
  beside each, since real no-credit or free-tier accounts can't be kept for recording.
- Inboxes: `FakeImap`'s `refuse_login:` gets a table of each `Inbox::PROVIDERS` provider's real NO
  text, plus a connect-level failure for no network. One table-driven `InboxConnectionTest` spec
  checks each maps to its named cause, with the raw server text kept.
- Brandfetch: WebMock the one known logo URL, a 200 image for "Logos work" and one response per
  `x-bf-error` reason, in a service spec.
- Copy: one request spec stubs the key-test services and checks #113's exact text and fix link
  for every outcome of all three.

**Demo**
- The demo loader's spec replaces `spec/db/seeds_spec.rb`. It asserts everything section 8 lists
  and checks relative dates under `travel_to`. Two thin specs show `db:seed` and the demo button
  both call it.
- Guards: sync, extraction and Send on each get a spec at their entry point showing nothing runs in
  demo (no `FakeImap` login, no LLM request). A request spec shows Test connection, Send on, Look up
  again and Add Inbox answer "Not available in demo".
- Nothing leaves the machine: one spec loads the demo, runs every scheduled job and asserts WebMock
  saw no request with no keys saved, and only Brandfetch and Company profile lookups once those keys
  are saved.
- Model specs: the tracker counts as empty with an Inbox that has a saved password and no mail read.
  Reset demo and Set it up for real keep the LLM keys, the Brandfetch client ID and an unread Inbox,
  and reset the rest of Settings.

**`bin/setup` preflight**
- `Preflight`'s spec uses canned outputs: wrong Ruby version, each version manager's hint, Redis
  6.0.16, something already on `REDIS_PORT`, Fedora's Valkey.
- The `sh` preflight gets one spec running it with a temporary `PATH` of stub executables. Real
  macOS and Fedora machines are not tested in CI.

## 10. Build slices

Each slice is one implementation issue, sized for one agent session. "Needs" lists the slices that
must merge first, also wired as GitHub issue dependencies. N1 to N5 can start at once. The issues
carry the detail; this list is the order.

| # | Slice | Needs |
|---|---|---|
| N1 | [`bin/setup` checks prerequisites](https://github.com/rclark72/interview-tracker/issues/117) | none |
| N2 | [LLM key test on save](https://github.com/rclark72/interview-tracker/issues/118) | none |
| N3 | [Inbox and Brandfetch tests name the cause](https://github.com/rclark72/interview-tracker/issues/119) | none |
| N4 | [LLM key status after setup](https://github.com/rclark72/interview-tracker/issues/120) | N2 |
| N5 | [Demo loader replaces the seeds](https://github.com/rclark72/interview-tracker/issues/121) | none |
| N6 | [First-run welcome and checklist](https://github.com/rclark72/interview-tracker/issues/122) | N2, N3 |
| N7 | [Finish, Finish later and the setup banners](https://github.com/rclark72/interview-tracker/issues/123) | N6 |
| N8 | [Demo mode](https://github.com/rclark72/interview-tracker/issues/124) | N5, N7 |
