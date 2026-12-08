# Onboarding prerequisites: what `bin/setup` should check

Research for [issue #105](https://github.com/rclark72/interview-tracker/issues/105), 2026-12-08.

**Question.** How should `bin/setup` detect whether Ruby (the version in `.tool-versions`),
SQLite and Redis are present and usable on macOS, Debian/Ubuntu and Fedora? What exact install
command should it print for each missing one, given mise, asdf, rbenv, chruby and Homebrew? And
what else does a fresh machine trip on before `bin/dev` starts?

## Short answer

- **Ruby.** This is the only check that has to run before anything else, and it must not depend
  on the right Ruby being there already. Compare `ruby -e 'print RUBY_VERSION'` with the
  `ruby` line in `.tool-versions` (3.3.14), using an exact match, as Bundler's
  `ruby file: ".tool-versions"` does. Then print the install command for whichever version
  manager is on the machine. **rbenv and chruby do not read `.tool-versions`**, so for them the
  hint must also select the version.
- **SQLite: no check is needed.** The locked `sqlite3` 2.10.2 gem ships precompiled for every
  platform in `Gemfile.lock` and has SQLite 3.54.1 built in. It does not link a system
  `libsqlite3`. The `sqlite3` command-line tool is optional (only `bin/rails dbconsole` uses it).
- **Redis: three checks.** `redis-server` and `redis-cli` must both be on PATH (the Procfile runs
  both). Version must be **7.0 or later**: Sidekiq 8 refuses older versions, and Ubuntu 22.04's
  own package is 6.0.16. **Nothing may already listen on `REDIS_PORT`**: Debian/Ubuntu packages
  start a system Redis on 6379, which makes the Procfile's `redis` process fail and foreman then
  stops everything. On Fedora 41 and later, Redis is Valkey, and you install it as
  `valkey valkey-compat-redis`.
- **Other things a fresh machine hits:** a C compiler and `make`, because about a dozen locked
  gems compile at `bundle install`. A Ruby built without libyaml or OpenSSL. Bundler 4.0.18 is
  pinned in the lockfile. Something already on port 3000. Foreman itself is fine: it is in the
  Gemfile.

## Repo facts this rests on

- `.tool-versions`: `ruby 3.3.14`. `Gemfile`: `ruby file: ".tool-versions"`. There is no
  `.ruby-version`.
- `bin/setup` is a Ruby script (`#!/usr/bin/env ruby`). It runs `bundle check || bundle install`,
  then `bin/rails db:prepare`, then `exec bin/dev`.
- `bin/dev` runs `bundle exec foreman start -f Procfile`. The Procfile runs `redis-server --port
  ${REDIS_PORT:-6379}`, a Sidekiq process that loops on `redis-cli -p ... ping`, and `bin/rails
  server -p ${PORT:-3000}`.
- `Gemfile.lock`: `BUNDLED WITH 4.0.18`. PLATFORMS: `aarch64-linux-gnu/musl`, `arm-linux-gnu/musl`,
  `arm64-darwin`, `x86_64-darwin`, `x86_64-linux-gnu/musl`. `sqlite3 2.10.2`, `nokogiri` and
  `prism` are locked as platform gems. `sidekiq 8.1.8`.
- These locked gems have C extensions and no platform build, so they compile from source:
  `bigdecimal`, `bootsnap`, `date`, `debug`, `erb`, `io-console`, `json`, `msgpack`, `nio4r`,
  `puma`, `racc`, `websocket-driver`. `psych` is not in the lockfile, so it is Ruby's own
  default gem.

## Ruby

### Detection

1. **The shebang problem.** `bin/setup` starts with `#!/usr/bin/env ruby`. With no Ruby on
   PATH, it dies with `env: ruby: No such file or directory` before any check can run. Under a
   mise or asdf shim with 3.3.14 not installed, the shim itself errors first. Ruby-side checks
   alone cannot produce a friendly message in those cases. Two options:
   - Make `bin/setup` a POSIX `sh` preflight that checks, then `exec`s the existing Ruby
     steps (for example, the current script moved to `bin/setup.rb`).
   - Keep it in Ruby, accept that "no Ruby at all" gets the shell's error, and document the
     fix in README. Apple deprecated the Ruby it bundles with macOS in the Catalina release
     notes, so do not rely on `/usr/bin/ruby` (an old 2.6) to run the checks. (This
     deprecation came from secondary reports; I did not confirm it against Apple's page.)
2. **The version check.** Read the `ruby` line from `.tool-versions`. Compare it with the output
   of `ruby -e 'print RUBY_VERSION'`, run from the repo root so that version managers pick up the
   directory's version. Require an exact match, because Bundler enforces the Gemfile's `ruby`
   directive. Run this check before `bundle install`, whose own error is far less helpful.
3. **Usable, not just present.** Run `ruby -e 'require "psych"; require "openssl"; require
   "zlib"'`. Ruby can build without libyaml, OpenSSL or zlib; RubyGems needs all three, and Rails
   needs YAML. A source build on a machine without `libyaml-dev`/`libyaml-devel` is the classic
   failure ([ruby-build wiki][rb-wiki]; [Building Ruby, 3.3][building-ruby]).
4. **Which manager, so the hint is right.** Check in this order and use the first match:
   - `command -v mise`
   - `command -v asdf`
   - `command -v rbenv`
   - chruby. Its command is a shell function, so a subprocess cannot run it. Detect it by
     `RUBY_ROOT` being set, or by a `/opt/rubies` or `~/.rubies` directory.
   - none of these.

### Which manager reads what

| Manager | Reads `.tool-versions`? | Source |
|---|---|---|
| mise | Yes: "mise reads `.tool-versions` files" | [mise FAQ][mise-faq] |
| asdf | Yes, it is asdf's own file. It reads `.ruby-version` only with `legacy_version_file = yes` | [asdf-ruby][asdf-ruby] |
| rbenv | No. It scans for `.ruby-version` | [rbenv README][rbenv] |
| chruby | No. `auto.sh` checks "the current and parent directories for a .ruby-version file" | [chruby README][chruby] |

rbenv and chruby users can install 3.3.14 and still get the wrong Ruby in this directory. The
hint has to select the version too. Two ways:

- The hint writes an untracked `.ruby-version`, and `.ruby-version` goes into `.gitignore`.
- The repo commits a `.ruby-version` next to `.tool-versions`. That means two files to bump
  together. mise reads `.ruby-version` only after you opt in with `mise settings add
  idiomatic_version_file_enable_tools ruby` ([mise Ruby][mise-ruby]).

### Command to print when Ruby is missing or the version is wrong

`V` is the version from `.tool-versions`.

| Detected | Print |
|---|---|
| mise | `mise install` (installs everything in `.tool-versions`) |
| asdf | `asdf plugin add ruby https://github.com/asdf-vm/asdf-ruby.git` (if `asdf plugin list` lacks ruby), then `asdf plugin update ruby && asdf install ruby V` ([asdf-ruby][asdf-ruby]) |
| rbenv | `rbenv install V && rbenv local V`. If `rbenv install -l` doesn't know V, first update ruby-build: `brew upgrade ruby-build`, or `git -C "$(rbenv root)"/plugins/ruby-build pull` ([rbenv][rbenv]) |
| chruby | `ruby-install ruby V && echo V > .ruby-version`, then open a new shell ([chruby][chruby], [ruby-install][ruby-install]) |
| none | Recommend mise: on macOS `brew install mise`, elsewhere `curl -fsSL https://mise.run \| sh`. Then add the activation line, e.g. `echo 'eval "$(~/.local/bin/mise activate bash)"' >> ~/.bashrc` (or `mise activate zsh`), open a new shell and run `mise install` ([mise getting started][mise-start]) |

Notes:

- **mise usually skips compiling.** It downloads a precompiled CRuby from jdx/ruby where one
  exists: macOS arm64, and Linux arm64 and x86_64 with glibc. Otherwise it compiles with
  ruby-build ([mise Ruby][mise-ruby]). On most machines, mise is therefore the path with the
  fewest build dependencies.
- **asdf, rbenv and source builds through mise all use ruby-build**, which needs its suggested
  build environment first ([ruby-build wiki][rb-wiki]):
  - macOS: `xcode-select --install`, then `brew install openssl@3 readline libyaml gmp autoconf`
  - Debian/Ubuntu: `sudo apt-get install build-essential autoconf libssl-dev libyaml-dev zlib1g-dev libffi-dev libgmp-dev rustc`
    (`rustc` is only for YJIT)
  - Fedora: `sudo dnf install -y autoconf gcc rust patch make bzip2 openssl-devel libyaml-devel libffi-devel readline-devel gdbm-devel ncurses-devel perl-FindBin`
- **ruby-install installs build dependencies itself** by default, through apt, dnf, brew and
  others ([ruby-install][ruby-install]).
- **Print the build-environment line too** whenever the Ruby is not usable (the psych, openssl
  or zlib check fails). The fix is to install those packages and then reinstall Ruby.
- **Ruby 3.3.14 is current.** It was released 2026-11-18 with security fixes
  ([ruby-lang.org news][ruby-news]). Version managers whose definitions are older than that
  will not list it, hence the "update ruby-build / plugin" hints.

## SQLite

**Do not check for SQLite.** Evidence:

- **Native gems are the recommended install.** sqlite3-ruby ships native (precompiled) gems
  for all the platforms in our lockfile (glibc 2.29 or later on Linux) and says "the native gem
  is the recommended way to install sqlite3-ruby". Since v1.5.0 "the latest available version
  of libsqlite3 is packaged with the gem" ([sqlite3-ruby INSTALLATION.md][sqlite-install]).
- **Checked directly.** I fetched `sqlite3-2.10.2-x86_64-linux-gnu.gem` and ran `ldd` on its
  `lib/sqlite3/3.3/sqlite3_native.so`. It links only libc, libm, libz, libdl and libpthread,
  with no `libsqlite3`, and the string `3.54.1` (SQLite's version) is built into it.
- **The one exception.** A machine with no matching native gem compiles from source. That needs
  a compiler and `pkgconf` ([INSTALLATION.md][sqlite-install]). Examples are glibc older than
  2.29, or a platform missing from PLATFORMS. The compiler check below covers this.
- **Optional extra.** To get `bin/rails dbconsole` working, print `brew install sqlite`,
  `sudo apt install sqlite3` or `sudo dnf install sqlite` as a hint, without failing.

The README's "Needs ... SQLite" can drop SQLite, or say "SQLite comes with the gem".

## Redis

### Detection

1. **Present.** `command -v redis-server` and `command -v redis-cli`. The Procfile needs both:
   the Sidekiq line loops on `redis-cli ping`, so with `redis-cli` missing it waits forever.
2. **Recent enough.** Parse `redis-server --version` (`... v=X.Y.Z ...`) and require 7.0.0 or
   later. Sidekiq 8 needs "Redis 7.0+, Valkey 7.2+ or DragonflyDB 1.27+"
   ([Sidekiq 8.0 upgrade notes][sidekiq8]). `Sidekiq::CLI#run` raises "You are connected to
   Redis #{ver}, Sidekiq requires Redis 7.0.0 or greater" ([sidekiq cli.rb][sidekiq-cli]).
   Valkey reports a Redis-compatible version, and Valkey 8.x satisfies the check.
3. **Port free.** `redis-cli -p ${REDIS_PORT:-6379} ping` should *fail*. If it answers `PONG`,
   another Redis already holds the port. The Procfile's `redis-server` then exits because it
   cannot bind the port, and foreman takes web and Sidekiq down with it. Print the fix: stop the
   service (`brew services stop redis`, or `sudo systemctl disable --now redis-server` / `valkey`),
   or set `REDIS_PORT` in `.env`.

### What each platform ships

| Platform | Package and version | Usable? |
|---|---|---|
| macOS (Homebrew) | `redis` 8.12.2, installs `redis-server` and `redis-cli`. Conflicts with the `valkey` formula ([formula][brew-redis]) | Yes |
| Ubuntu 24.04 | `redis-server` 7.0.15, depends on `redis-tools` (`redis-cli`) ([packages.ubuntu.com][ubuntu-noble]) | Yes |
| Ubuntu 22.04 | `redis-server` **6.0.16** ([packages.ubuntu.com][ubuntu-jammy]) | **No**, too old for Sidekiq 8 |
| Debian 12 (oldstable) | 7.0.15 ([tracker.debian.org][debian-redis]) | Yes |
| Debian 13 (stable) | 8.0.2 ([tracker.debian.org][debian-redis]) | Yes |
| Fedora 41 and later | Redis replaced by Valkey ([Fedora change][fedora-valkey]). `valkey-compat-redis` is in F43–F45 and Rawhide ([packages][fedora-compat]) | Yes, with the compat package |

### Command to print

| Platform (detect with `uname`, and `ID`/`ID_LIKE` in `/etc/os-release`) | Print |
|---|---|
| macOS | `brew install redis` |
| Debian / Ubuntu, distro version 7.0 or later | `sudo apt install redis-server && sudo systemctl disable --now redis-server` (the apt package starts a system service on 6379 that would clash with the Procfile's own Redis) |
| Ubuntu 22.04 and other older ones | Redis's own APT repository ([redis.io apt][redis-apt]): `sudo apt-get install lsb-release curl gpg && curl -fsSL https://packages.redis.io/gpg \| sudo gpg --dearmor -o /usr/share/keyrings/redis-archive-keyring.gpg && sudo chmod 644 /usr/share/keyrings/redis-archive-keyring.gpg && echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(lsb_release -cs) main" \| sudo tee /etc/apt/sources.list.d/redis.list && sudo apt-get update && sudo apt-get install redis` |
| Fedora | `sudo dnf install valkey valkey-compat-redis` (the compat package gives the `redis-server`/`redis-cli` names the Procfile uses) ([Valkey install docs][valkey-install]) |

Running `bin/dev` doesn't need a service: the Procfile starts its own `redis-server` with
persistence off. Never print `systemctl enable`/`brew services start` as part of the fix.

## Other things a fresh machine trips on before `bin/dev` runs

1. **No C compiler or make.** Twelve locked gems build C extensions at `bundle install`; see
   "Repo facts". With a precompiled Ruby from mise, this is the first failure on a bare machine.
   - Check: `command -v cc && command -v make`. On macOS, use `xcode-select -p` instead: the
     `cc` stub exists before the Command Line Tools are installed and pops up a dialog.
   - Print: macOS `xcode-select --install`; Debian/Ubuntu `sudo apt install build-essential`;
     Fedora `sudo dnf install gcc make`.
2. **Ruby without libyaml or OpenSSL.** Use the `require "psych"`/`openssl`/`zlib` check
   above. Fix it by installing the ruby-build build environment and reinstalling Ruby.
3. **Bundler version.** The lockfile pins Bundler 4.0.18, while Ruby 3.3 ships an older Bundler.
   Since Bundler 2.3 with RubyGems 3.3 or later, `bundle install` installs the locked version
   and re-runs itself with it ([RubyGems blog][bundler-23]). Bundler 4.0 needs Ruby 3.2 or later
   and RubyGems 3.4.1 or later ([compatibility table][bundler-compat]). No action is needed, but
   the first run needs network access to rubygems.org. A machine-wide Ruby with a read-only gem
   directory (`/usr/lib/ruby`) fails here, which is one more reason to use a version manager.
4. **Foreman.** It is in the Gemfile (`gem "foreman", require: false`) and `bin/dev` runs it with
   `bundle exec`, so there is nothing to install. Know its behaviour, though: when any process
   exits, foreman stops them all. A missing `redis-server` therefore shows up as a short burst of
   output ending in `redis.1 exited with code 127`, which is why the Redis checks must run before
   `exec bin/dev`.
5. **Port 3000 in use.** Puma fails to bind and foreman stops everything. Check
   `PORT`/3000 the same way and suggest `PORT=3001 bin/dev`.
6. **Version-manager activation.** mise and rbenv only switch Ruby after their shell hook is in
   the rc file and a new shell has been opened (see the [mise getting started][mise-start] and
   [rbenv][rbenv] docs). "I installed 3.3.14 but `ruby -v` still says the old one" is this.
   Print "open a new terminal" after every Ruby hint.
7. **Chrome/Chromium** is needed only for system specs (Cuprite) and is out of scope for
   `bin/setup`.

## Suggested order of checks in `bin/setup`

1. Ruby present, exact version, and psych, openssl and zlib load.
2. Compiler and make present.
3. `bundle install`.
4. `redis-server` and `redis-cli` present, version 7.0 or later.
5. Encryption keys, then `db:prepare` (unchanged).
6. Before `exec bin/dev`, nothing on `REDIS_PORT` or `PORT`.

Collect every failure, print one block of commands for this OS and version manager, and exit
non-zero. Don't stop at the first failure, so a newcomer fixes everything in one pass.

## Sources

[rb-wiki]: https://github.com/rbenv/ruby-build/wiki/Home
[building-ruby]: https://docs.ruby-lang.org/en/3.3/contributing/building_ruby_md.html
[mise-faq]: https://mise.jdx.dev/faq.html
[mise-ruby]: https://mise.jdx.dev/lang/ruby.html
[mise-start]: https://mise.jdx.dev/getting-started.html
[asdf-ruby]: https://github.com/asdf-vm/asdf-ruby
[rbenv]: https://github.com/rbenv/rbenv
[chruby]: https://github.com/postmodern/chruby
[ruby-install]: https://github.com/postmodern/ruby-install
[ruby-news]: https://www.ruby-lang.org/en/news
[sqlite-install]: https://github.com/sparklemotion/sqlite3-ruby/blob/main/INSTALLATION.md
[sidekiq8]: https://github.com/sidekiq/sidekiq/blob/main/docs/8.0-Upgrade.md
[sidekiq-cli]: https://github.com/sidekiq/sidekiq/blob/main/lib/sidekiq/cli.rb
[brew-redis]: https://formulae.brew.sh/formula/redis
[ubuntu-noble]: https://packages.ubuntu.com/noble/redis-server
[ubuntu-jammy]: https://packages.ubuntu.com/jammy/redis-server
[debian-redis]: https://tracker.debian.org/pkg/redis
[fedora-valkey]: https://fedoraproject.org/wiki/Changes/Replace_Redis_With_Valkey
[fedora-compat]: https://packages.fedoraproject.org/pkgs/valkey/valkey-compat-redis/
[valkey-install]: https://valkey.io/topics/installation
[redis-apt]: https://redis.io/docs/latest/operate/oss_and_stack/install/install-stack/apt/
[bundler-23]: https://blog.rubygems.org/2022/01/23/bundler-v2-3.html
[bundler-compat]: https://guides.rubygems.org/bundler-compatibility

- ruby-build wiki, suggested build environment: <https://github.com/rbenv/ruby-build/wiki/Home>
- Building Ruby (3.3): <https://docs.ruby-lang.org/en/3.3/contributing/building_ruby_md.html>
- mise FAQ / Ruby / Getting started: <https://mise.jdx.dev/faq.html>, <https://mise.jdx.dev/lang/ruby.html>, <https://mise.jdx.dev/getting-started.html>
- asdf-ruby: <https://github.com/asdf-vm/asdf-ruby>
- rbenv: <https://github.com/rbenv/rbenv>
- chruby: <https://github.com/postmodern/chruby>; ruby-install: <https://github.com/postmodern/ruby-install>
- Ruby releases: <https://www.ruby-lang.org/en/news>
- sqlite3-ruby installation: <https://github.com/sparklemotion/sqlite3-ruby/blob/main/INSTALLATION.md>
- Sidekiq 8.0 upgrade notes: <https://github.com/sidekiq/sidekiq/blob/main/docs/8.0-Upgrade.md>; version check in <https://github.com/sidekiq/sidekiq/blob/main/lib/sidekiq/cli.rb>
- Homebrew redis: <https://formulae.brew.sh/formula/redis>
- Ubuntu packages: <https://packages.ubuntu.com/noble/redis-server>, <https://packages.ubuntu.com/jammy/redis-server>
- Debian tracker: <https://tracker.debian.org/pkg/redis>
- Fedora: <https://fedoraproject.org/wiki/Changes/Replace_Redis_With_Valkey>, <https://packages.fedoraproject.org/pkgs/valkey/valkey-compat-redis/>
- Valkey installation: <https://valkey.io/topics/installation>
- Redis APT repo: <https://redis.io/docs/latest/operate/oss_and_stack/install/install-stack/apt/>
- Bundler 2.3 version locking: <https://blog.rubygems.org/2022/01/23/bundler-v2-3.html>; compatibility: <https://guides.rubygems.org/bundler-compatibility>

Not verified against a primary source: Apple's Catalina note deprecating the bundled Ruby (only
seen in secondary reports), and whether the jdx/ruby precompiled builds include 3.3.14
specifically.
