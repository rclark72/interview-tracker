# Coding standards

Review applies every rule below to the diff. The rules a script can check already run as specs
under `spec/repo/`, so a red spec there means the same thing as a review finding.

## Language

- Copy and comments use the terms in `GLOSSARY.md`, capitalised as the Glossary writes them: the
  **Demo**, a **Backfill**, an **Inbox**. Keep strings that a spec in `docs/` quotes word for word,
  even where they use lower case ("Reset demo"). `spec/repo/glossary_copy_spec.rb` catches the
  _Avoid_ words that are never right in copy. Review catches the rest, such as "step" meaning
  **Stage**.

## Specs

- The network stays blocked: WebMock answers every HTTP call, and `FakeImap` stands in through
  `Imap::Session.connect`.
- A provider's error fixture is written by hand from that provider's error docs, with the doc URL
  in a comment beside it. Fixtures used in more than one spec go in `spec/support/` (Anthropic's are
  in `LlmSpecHelpers`) and keep their URL there.
- A spec asserts the outcome (a status, a record, a job queued), not the copy. One request spec per
  feature checks the exact text and links.
- System specs are long single-journey examples, one per journey the feature's spec names.

## Docs that travel with the code

- Code that goes against an ADR in `docs/adr/` either amends the ADR in the same PR or cites the ADR
  in a comment that says why the exception is fine.
- When a change alters behaviour that `README.md` or a comment describes, update that text in the
  same PR.
- A doc that a comment names must exist on `main`. `spec/repo/doc_references_spec.rb` checks this.

## Migrations

- Create migrations with `bin/rails generate migration` so the version is a real timestamp.
  Branches are built in parallel, and hand-picked numbers collide when they merge.
  `spec/repo/migration_versions_spec.rb` checks this.
