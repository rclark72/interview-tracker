# Company profiles come from the web

Release one left web enrichment out of scope, but an Opportunity without the Company's logo, size,
funding and what it does is hard to prepare for, so each Company now gets a Company profile looked
up from the web. The facts come from the LLM already set up for extraction, using its provider's
web search (at most 5 searches a lookup: Anthropic and OpenAI take that cap in the request, while
Gemini's Google Search takes none and searches as it sees fit), and the logo from Brandfetch's
free Logo API. The lookup is anchored on the Company's email domain because names collide; a
lookup by name alone, or one whose website matches none of the email domains, is flagged for the
owner. The profile's website never becomes an email domain, so a wrong lookup can't change which
mail is recognised.

## Considered Options

- **Paid company-data APIs** (Crunchbase, People Data Labs and similar) for funding and size:
  rejected for cost and another key, in a single-user app that already pays for an LLM.
- **Owner-editable profile fields** that lock like Role fields: rejected as a lot of UI for data
  the owner rarely corrects. The owner can only say "wrong company" and give the right website.

## Consequences

- Brandfetch's terms say Logo API images must be hotlinked, never downloaded or re-hosted, so the
  logo is not stored and Brandfetch sees which Companies the owner opens. Initials stay as the
  fallback when there is no client ID or the image fails.
- Testing a saved client ID is the one server-side request: it fetches one known logo to read
  Brandfetch's `x-bf-error` header, and throws the image away without storing or showing it
  (onboarding spec section 5). That is a check of the key, not a download or re-host of a logo.
- The brand colour is not Brandfetch's, whose Brand API needs a server key and has a small free
  quota, and a hotlinked logo can't be sampled. It is the colour the Company's homepage declares
  (its theme-color tag, then its web manifest), else the colour derived from the name.
- Two Companies whose Company profiles give the same website or LinkedIn page, or where one's
  website is one of the other's email domains, are merged automatically
  ([ADR 0004](0004-every-merge-automatic-and-undoable.md)). A Flagged Company profile merges nothing
  until the owner confirms it.
- Profiles are not refreshed on a schedule. Funding goes stale, so each profile shows when it was
  looked up, and the owner can look it up again.
