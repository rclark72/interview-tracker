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

`SYNC_SCHEDULE=0` turns the scheduled sync off (on by default). Nothing is scheduled yet.

## Specs

```sh
bundle exec rspec
```

Specs need no network (WebMock blocks everything but the test server on localhost) and no Redis
(Sidekiq runs in fake mode), and use fixed test-only encryption keys. System specs (`spec/system`)
drive headless Chrome through Cuprite, so they need Chrome installed but no chromedriver; set
`BROWSER_PATH` to use another Chrome or Chromium.

`tools/sample_fetcher` is a separate tool with its own Gemfile; see its README.
