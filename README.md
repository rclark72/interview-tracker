# Interview tracker

A single-user, locally run Rails app that reads the owner's inboxes, finds interview-related
email and tracks Opportunities. The build follows [docs/release-one-spec.md](docs/release-one-spec.md).

## Setup

Needs Ruby (version in `.tool-versions`), SQLite and Redis.

```sh
bin/setup   # installs gems, writes encryption keys once, prepares the database, then runs bin/dev
bin/dev     # starts web (PORT, default 3000), Sidekiq and Redis (REDIS_PORT, default 6379)
```

`bin/setup` writes the Active Record encryption keys to
`~/.config/interview-tracker/encryption.env` (mode 600) the first time and never replaces them.
Every checkout reads that file. Back it up: if it is lost, saved passwords and API keys must be
entered again.

`SYNC_SCHEDULE=0` turns the scheduled sync off. It is on by default in the main checkout and off
by default in branch worktrees. The schedule runs inside Sidekiq: it polls every Inbox at startup
(the first poll of an Inbox is its 2-month backfill), then every 15 minutes. "Sync now" on Home
polls at once, wherever the app runs.

## Settings

Open `/settings` to save each Inbox's address and app password, test the connection, and save
an API key per LLM provider with the model in use. Saved secrets are never shown again, only
replaced. A banner on every page lists what is left to set up, and another names any Inbox whose
login was refused: it is not read again until a new password is saved or Test connection succeeds.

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

Inbox polling stays off in branches, so only main syncs on a schedule. "Sync now" in a branch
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

`bin/rails replay --prefilter-only` runs the prefilter rules over the labelled samples the
[sample fetcher](tools/sample_fetcher/README.md) saved in `SAMPLES_DIR` (default
`~/interview-tracker-samples`, refused if inside a git repository). It makes no LLM call and
writes nothing. Samples go in date order, and an earlier labelled interview Email's sender and
thread count as known, standing in for the Contacts and links extraction would have made.

It prints a Markdown report: interview Emails stopped first, then Lookalikes that passed, a count
per rule, and every Email with the rule that decided it. It exits 1 if any interview Email is
stopped. The owner's own sent mail skips the rules, as in the app; it is recognised by the
checkout's Inbox addresses, or by `GMAIL_ADDRESS` and `FASTMAIL_ADDRESS`.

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
