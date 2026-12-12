# Every merge can be automatic, and every merge can be undone

ADR 0002 let the tracker merge only Opportunities on its own. Companies and Contacts stayed
hand-only because a wrong merge spreads to every Opportunity they are on, and hand merges could not
be undone. The owner still had to merge the obvious duplicates by hand: "Acme" next to "Acme, Inc.",
a Contact known by name only next to the same person with an address, and the same person writing
from two addresses. Each of those took a per-field picker. Now every Merge (Opportunities,
Companies, Agencies and Contacts) works the same way. The tracker makes it on its own when it is
sure, and the owner makes it from a picker followed by one confirm screen. Every Merge records what
moved, so it can be undone from its Flag or from the history of the record that carried on, with no
time limit. Undo is what makes a wrong Company or Contact merge acceptable.

No details are picked. The record that carries on keeps its filled values and takes the other's
where its own are empty. Each real conflict becomes a Suggested change, and a Locked field keeps
the owner's value. This is the rule extraction already follows ("filled fields never overwrite").
It also removes the special picks and the locked-conflict exception that Automatic merges needed.
The one pick left is between two Contacts' different confirmed Contact profiles: a hand merge's
confirm screen asks which is theirs, and the other is thrown away as not them.

The tracker is sure, and merges on its own, when:

- **Opportunities**: ADR 0002's two rules, kept here now that ADR 0002 is gone, except that the
  Agency no longer matters (a Company's own mail rarely names the recruiter). An
  Email reveals the Company of one, and that Company has exactly one other live Opportunity, whose
  Role title is similar or blank (one title's words all inside the other's). Or two live
  Opportunities at one Company, whatever their Agencies, have either the same Role title once
  abbreviations and filler are stripped, or, as the only two live there, a blank Role title on
  either side (an applicant tracking system's receipt often names no Role). Otherwise "similar"
  titles still only get a suggestion, because "Software Engineer" and "Senior Software Engineer"
  can be two real openings.
- **Companies**: their Company profiles give the same website or LinkedIn page, one's Company
  profile gives a website that is one of the other's email domains, or the owner renames one to the
  other's name. A website on a subdomain, or an email domain on a subdomain of a website, proves
  nothing: it may be another company under a parent's domain. A LinkedIn page is its company slug,
  so its subpages are the same page. A Company profile Flagged as possibly the wrong company counts
  only once the owner confirms it. Any Company merge, the owner's from the picker included, that
  leaves two Opportunities the tracker is sure of merges those too, each with its own Flag, and undoing the Company merge undoes them; that alone
  doesn't mark the Opportunities not the same, as the owner judged only the Companies. One whose
  kept Opportunity has been merged away since stays merged, with its Flag, and the Companies split
  anyway.
- **Agencies**: the owner renames one to the other's name. Agencies have no profile.

A rename to another's name merges even a pair once called not the same, or whose Merge was undone,
because the rename is the owner's newer word. The one already called that keeps its name: the
renamed one's old name leaves no Suggested change, as the owner has just replaced it, and the name
as typed becomes one when it reads otherwise (another case or legal suffix).
- **Contacts**: they have the same confirmed Contact profile, or the same full name (two or more
  words) at the same Company or Agency. Never when both have a confirmed Contact profile and the two
  differ, because the owner has already said they are two people.

Anything less sure becomes a Merge suggestion, now for every kind. Before any of this applies, the
tracker avoids making the duplicate at all: Company and Agency names match once legal suffixes
("Inc", "LLC", "Ltd") and punctuation are ignored, and a Company profile's website matches an
existing Company's domain. A Merge is for sameness that only shows up later. A Company recorded as
an Agency, or the other way round, is a hand correction and not a Merge.

Supersedes ADR 0002 ("Opportunities can merge automatically"), which was deleted once this was
built; its Opportunity rules are stated above.

## Considered Options

- **Hand merges stay permanent, automatic ones can be undone** (ADR 0002): dropped. Two kinds of
  merge with different rules was a surprise, and an undoable merge is what makes automation safe
  for Companies and Contacts.
- **Keep the per-field picker**: dropped. Suggested changes already handle "the Email says
  something else" for each field, and a merge conflict is the same situation.
- **Loosen the Opportunity rules now that every merge can be undone**: rejected. A wrong
  Opportunity merge is harder to spot than a wrong Contact merge.

## Consequences

- Hand merges have to record what moved, as automatic ones already do.
- Undoing a Merge also removes the Suggested changes it created.
- Hand merges made before this change kept no record, so they stay permanent.
- When this ships, a one-time pass checks existing Companies, Agencies and Contacts, and the open
  Merge suggestions, against these rules, and merges the sure ones, each with a Flag. It runs once
  the app next starts, not in the migration: each Merge queues jobs, and setup migrates before the
  job queue is up.
- The one-time pass has one rule of its own: two Companies, or two Agencies, whose names are the
  same once case, punctuation and legal suffixes are ignored are sure, and go into the older. The
  name matching above would never have made the second; trackers made before it can hold both.
  Afterwards, two such names can't both exist, so the rule has nothing more to find.
- A Merge or Undo of two Companies looks the kept Company's profile up again, and so does a rename,
  only once an LLM key is saved, like a new Company (onboarding spec, section 8). Before that
  nothing is stored, and saving a key looks up every Company without a profile. Only the owner's
  "Look up again" goes ahead without a key, to say that one is needed.
