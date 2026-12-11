# Opportunities can merge automatically

Superseded by [ADR 0004](0004-every-merge-automatic-and-undoable.md): every Merge, hand merges
included, can now be undone. This ADR stays until ADR 0004's last slice (M8,
https://github.com/rclark72/interview-tracker/issues/205) deletes it, because code and specs still
cite it for the Opportunity rules, which ADR 0004 keeps unchanged.

Release one merged duplicates by hand only, and a merge could not be undone, so the tracker never
risked combining two real openings. In practice the owner kept merging the same obvious duplicates
by hand: an Agency's Opportunity once its Company was revealed, and two Opportunities at one
Company with the same Role. So the tracker now makes an Automatic merge of two Opportunities when
it is sure, and makes a Merge suggestion as before when it is not. Companies and Contacts are
still merged by hand only, because a wrong merge of either spreads to every Opportunity they are on.

"Sure" is deliberately strict. A revealed Company merges only when it has exactly one other live
Opportunity, with a similar or blank Role title. Otherwise both Opportunities must have the same
Agency or none, and the same Role title once abbreviations and filler are stripped, or, when they
are the only two live Opportunities at the Company, a blank Role title on either side (added
after an applicant tracking system's "we've received your resume", naming no Role, started a
second Opportunity beside the one a job board's receipt had started); the looser
"similar title" check (one title's words all inside the other's) still only suggests, because
"Software Engineer" and "Senior Software Engineer" can be two real openings. A field the owner
locked keeps the owner's value, and when both sides locked a field with different values the
tracker suggests instead of picking for them. (Since [ADR 0004](0004-every-merge-automatic-and-undoable.md)
no merge picks: two locked values that differ leave a Suggested change, not a Merge suggestion.)

## Considered Options

- **Keep hand merges only, but make them one click** (default picks, a "Merge all" button):
  rejected because the owner still has to act on every obvious duplicate.
- **Match the Email to the existing Opportunity so no duplicate starts**: rejected for these two
  cases because at the time of the first Email the Company or Role isn't known yet; the duplicate
  only becomes visible later.
- **A setting to turn automatic merges off**: rejected as clutter, given the strict rules and Undo.

## Consequences

- Every Automatic merge leaves a Flag, and undoing it splits the pair apart again: the merged-away
  Opportunity gets back what it had at the merge, anything that arrived since stays on the kept
  one, and the pair is recorded as not the same so it is never merged automatically again. A merge
  the owner makes by hand still cannot be undone. That asymmetry is on purpose: the owner chose
  the hand merge, but didn't choose the automatic one.
- An automatic merge has to record what moved, so it can be split apart again. A hand merge
  doesn't need to.
- When this ships, the open Merge suggestions are checked once against the new rules, and the
  ones that pass are merged automatically, each with its Flag.
