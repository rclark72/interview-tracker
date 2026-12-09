# Contact profiles come from LinkedIn through Apify

An Interview is easier to prepare for when the owner knows who is across the table, so each
interviewer and hiring manager can get a Contact profile from their public LinkedIn page, and each
Interview an Interviewer brief built from it. LinkedIn's own terms forbid scraping, so the tracker
never scrapes with the owner's LinkedIn account: it runs third-party actors on Apify (harvestapi's
search-by-name and full-profile actors) that need no LinkedIn login or cookies, on the owner's own
Apify account and key. The same applies to the Owner profile. The web search about each Contact
that feeds their brief doesn't run on Apify: right after their profile arrives, the LLM provider in
use searches the web on the owner's LLM key, with the stronger model and at most 3 searches,
anchored on the name and Companies from that profile (contact profiles spec, section 6). The
tracker is single-user, and the owner, not the tracker, is responsible for how this data is used,
as Apify's terms (§5.8) already put it on the customer. Settings says so in one line under the
Apify key.

## Considered Options

- **Actors that use cookies or a logged-in LinkedIn account**: rejected because they put the
  owner's own LinkedIn account at risk.
- **LinkedIn's official API**: rejected because it doesn't give access to other people's profiles.
- **Paid people-data APIs** (People Data Labs and similar): rejected for another key and a higher
  cost per profile, in an app that already pays for an LLM.
- **The LLM's web search alone**: rejected because it finds and reads LinkedIn pages unreliably.
- **The owner pasting profile text by hand**: rejected as too much work for every interviewer.

## Consequences

- Nothing expires. A Contact profile, its copied photo, its web findings and its briefs are kept
  until the owner says "Not them", a "Look up again" or another pasted LinkedIn URL replaces them,
  or the Contact is deleted, which deletes all of it. A replacement rewrites only the briefs on
  proposed and scheduled Interviews: done and cancelled Interviews keep theirs as they were
  (contact profiles spec, section 7). Closing an Opportunity or removing the Apify key keeps them.
  There is no button to delete all LinkedIn data at once.
- "Not them" deletes for good, with one exception: the rejected LinkedIn URL is remembered, so the
  same person isn't offered again.
- Apify keeps run results on its side for months (4 on the Free plan), so the tracker deletes each
  search and lookup run from the owner's Apify account as soon as its results are copied. Otherwise
  "Not them" couldn't delete anything for good.
- Apify sees the names and Companies that are searched and the profiles that are looked up. The
  LLM provider sees each Contact's name, title and current and past Companies when it searches the
  web for them, right after their profile arrives, and the profiles and the web findings when it
  writes a brief. A key that can't search (a free Gemini key) looks no one up on the web.
- Web findings stay professional. A source counts only if it names both the person and their
  current or past Company. Personal social media, family, home, health and politics are always left
  out.
- Photos are copied, unlike ADR 0001's logos, which are hotlinked because Brandfetch's terms require
  it. LinkedIn's photo links expire, so a hotlinked photo would break. A Possible match's photo is
  the exception: it is LinkedIn's own link, over the person's initials for when it has expired,
  since it only helps the owner pick, and the slug is what confirms a match (contact profiles spec,
  section 4).
- Agency recruiters are never looked up, and the Demo never calls Apify to look anyone up. Saving
  an Apify key in the Demo runs only the key's free test, which looks nobody up, and nothing
  catches up (contact profiles spec, section 11).
