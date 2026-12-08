# Sample fetcher

A small, read-only tool that pulls the labelled email sample set for
[Collect a sample set of real emails](https://github.com/rclark72/interview-tracker/issues/4).
Plain Ruby, no Rails. Its `ReadOnlyMailbox` is meant to grow into the app's IMAP adapter later.

It only ever opens mailboxes with `EXAMINE` and fetches with `BODY.PEEK`, so it can't change,
move, delete or mark anything as read. A spec checks that.

## Setup

1. Create an app password:
   - Gmail: Google Account → Security → 2-Step Verification → App passwords. IMAP must be on in Gmail settings.
   - Fastmail: Settings → Privacy & Security → Manage app passwords → New, access "Mail (IMAP/POP/SMTP)".
2. Use Ruby 3.3.14, pinned in the repo's `.tool-versions` (macOS's built-in Ruby is too old):

   ```sh
   asdf plugin add ruby   # once
   asdf install           # from the repo root
   ```

3. Install gems:

   ```sh
   cd tools/sample_fetcher
   bundle install
   ```

4. Export credentials in your shell (don't save them in the repo):

   ```sh
   export GMAIL_ADDRESS=you@gmail.com GMAIL_APP_PASSWORD='xxxx xxxx xxxx xxxx'
   export FASTMAIL_ADDRESS=you@fastmail.com FASTMAIL_APP_PASSWORD='xxxxxxxxxxxxxxxx'
   # optional
   export FASTMAIL_MAILBOXES='INBOX,Jobs'       # default INBOX
   export GMAIL_MAILBOXES='[Gmail]/All Mail'    # default; localized Gmail may name it differently
   export SAMPLES_DIR=~/interview-tracker-samples  # default; must be outside any git repo
   ```

   Either account can be left out.

## Use

```sh
bin/samples list            # last 60 days; --days 120 to look further back
```

This writes `candidates.csv` to `SAMPLES_DIR`. Each row is a message whose sender or subject
looks job-related: likely interview mail plus lookalikes such as job alerts. Unrelated
mail is left out. The `guess` column is a rough first guess at its kind.

Open it in Numbers or Excel and put `y` in the `pick` column for about 30 interview emails
and 30 lookalikes. Keep whole threads together: rows from one thread share a `thread` value.
Then:

```sh
bin/samples fetch
```

This downloads each picked message to `SAMPLES_DIR/<inbox>/<g|f>-<uid>.eml` and adds a
row to `labels.csv`, pre-filled with `label`, `kind`, `thread`, and the subject as `note`.
Fill in `company`, `role` and `stage`, and correct `label` and `kind` where the guess was wrong.
Run `fetch` again any time you pick more. Files already saved and labelled are skipped.

## Tests

```sh
bundle exec rspec
```
