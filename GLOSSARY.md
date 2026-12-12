# Interview Tracker

Follows the owner's job search: which **Opportunities** are open, where each stands, and who is involved, all inferred from email.

## Language

**Opportunity**:
The owner's candidacy for one **Role** at one **Company**. The main thing the tracker follows. It can start before any **Interview** exists, for example when a recruiter first reaches out, and its **Company** may be unknown until an **Agency** reveals it. Reapplying after it closes starts a new **Opportunity**. Two **Opportunities** found to be the same are merged (a **Merge**).
_Avoid_: application (clashes with the framework's own Application), job, lead.

**Company**:
The organization that would employ the owner. Recognised by its own email domains, never by an applicant tracking system's or a personal mail domain.
_Avoid_: employer, client (when an **Agency** says "client" it means a **Company**).

**Company profile**:
What the web says about a **Company**: its logo, brand colour, what it does, industry, size, headquarters, year founded, whether it is public or private, its funding, its website and LinkedIn page, the sources, and when it was looked up. Looked up by the **Company**'s email domain, or by its name when it has no domain. The owner cannot edit it, only say it is the wrong company and give the right website.
_Avoid_: enrichment, company info, research (none of it comes from the owner's **Emails**).

**Contact profile**:
What LinkedIn and the web say about a **Contact** whose profile the owner has confirmed: their photo, headline, location, current position, past experience, education, about text and skills, their LinkedIn page, what reliable sources on the web say about their professional work (each with its source), and when it was looked up. It is looked up again only when the owner asks, and then replaces what was there. The owner cannot edit it, only say it is not them, which throws it away for good, with every **Interviewer brief** built from it. It stays with the person when their **Company** or **Agency** changes. When two **Contacts** with different ones are merged, the owner picks which to keep, and the other is thrown away as not them. **Agency** recruiters are never looked up.
_Avoid_: LinkedIn data, enrichment, candidate (the owner is the candidate).

**Owner profile**:
What LinkedIn says about the owner, from the LinkedIn page they give in Settings. It is what an **Interviewer brief** compares against to find common ground.
_Avoid_: my profile, résumé, CV.

**Interviewer brief**:
A short read for the owner on one **Contact** of one **Interview**, written by the LLM from their **Contact profile**, the **Role**, the **Company profile**, the **Interview** and the **Owner profile**: who they are, the common ground, what they are likely to probe, and openers. Written when the **Contact profile** arrives, and written again when it or the **Owner profile** is looked up again, or when the owner asks. A done or cancelled **Interview** keeps its briefs as they were.
_Avoid_: dossier, research, summary, insight.

**Possible match**:
A LinkedIn profile that might be a **Contact**'s, found by searching their name, waiting for the owner to say whether it is them. Confirming one makes it the **Contact profile**; the others are kept until the **Contact**'s name or **Company** changes.
_Avoid_: candidate (the owner is the candidate), suggestion (that is a **Suggested change** or **Merge suggestion**).

**Agency**:
An organization that places the owner with a **Company** but would not employ them. An **Opportunity** can come via an **Agency**.
_Avoid_: recruiter (that is a **Contact**), company.

**Role**:
The description of the position an **Opportunity** is for: title, level, location, remote, employment type (full-time, contract or contract-to-hire), compensation as stated, a link to the posting, and other stated details. It belongs to its **Opportunity** and can change without starting a new one.
_Avoid_: job listing (that is a published posting, out of scope for now).

**Contact**:
A person the owner deals with, recognised by their email addresses, or by name alone when no address is known yet. Works for a **Company** or an **Agency**, which can change over time.

**Participant**:
A **Contact**'s part in one **Opportunity**: recruiter, hiring manager or interviewer. A **Contact** can have several parts in one **Opportunity**. The owner can correct them when email got one wrong, which locks them until the owner unlocks them.
_Avoid_: role (that is the **Role**).

**Interview**:
One conversation within an **Opportunity**, with a time, a kind (phone screen, technical, onsite, other), its **Contacts**, and a status (proposed, scheduled, cancelled, done). A proposed **Interview** has no time yet. A reschedule moves the same **Interview**, which keeps the times it was moved from. A scheduled **Interview** is done once its time has passed. Two **Interviews** found to be the same conversation are folded into one.
_Avoid_: using "interview" for the whole process; that is the **Opportunity**.

**Round**:
An **Interview** that is proposed, scheduled or done, numbered in time order within its **Opportunity**. A cancelled **Interview** is not a **Round**.
_Avoid_: step, stage (that is the **Stage**).

**Inbox**:
One email account the tracker reads with an app password, from a known provider (Gmail, Fastmail, Yahoo, AOL, iCloud, Zoho or Proton Mail through its Bridge) or from any other IMAP server, with its address and its connection status (connected, failing, not set up). The owner can have any number of **Inboxes**, several from the same provider, and add one at any time; each is known by its address. Its provider never changes, and neither does its address once mail has been read from it. A failing **Inbox** is skipped until the owner fixes it. An **Inbox** with no mail read from it can be removed; one with mail can only be **Paused**. Each **Inbox** has its own **Backfill**.
_Avoid_: account, mailbox (a mailbox is a folder inside an **Inbox**).

**Paused**:
An **Inbox** the owner has stopped the tracker reading. Its **Emails** and **Conversations** stay on their **Opportunities**. The tracker still opens the full text of its stored **Emails** when needed, but reads no new mail. Being paused is the owner's choice, separate from the connection status, and a **Paused** **Inbox** is never reported as failing. When the owner resumes it, the mail that arrived meanwhile, at most two months of it, is read as a **Backfill**.
_Avoid_: disconnected, removed, archived.

**Backfill**:
The first read of a newly added **Inbox**, going back two months, or the catch-up read when a **Paused** **Inbox** resumes. What it brings in is old news: **Follow-ups** from it that were long overdue close as not needed, and **Opportunities** it moves to Ghosted are not **Flagged**. After a newly added **Inbox**'s **Backfill** the owner is asked once to skim the senders of its **Filtered emails**.
_Avoid_: import, initial sync.

**LLM key**:
The key the tracker uses to call the LLM, one per provider; the key of the model in use is the one that counts. Like an **Inbox** it is working or failing: failing once a call is refused because of the key (a wrong key or no credits), working again when a new key is saved or its test passes. Separately, it can search the web, can't (so **Company profiles** are not looked up), or that isn't known yet. While it is failing, **Emails** wait unextracted and **Company profile** lookups wait, and both catch up once it works again.

**Apify key**:
The key the tracker uses to look people up on LinkedIn through Apify, for **Contact profiles**, **Possible matches** and the **Owner profile**. Without one, none of these are looked up, and those already kept stay. Like the **LLM key** it is working or failing: failing once a test or a lookup is refused because of the key (a wrong key or no credit left), working again when a new key is saved or its test passes. While it is failing, lookups and searches wait, and the owner's own choices still count; they catch up once it works again.
_Avoid_: LinkedIn key, scraper key.

**Email**:
A message from one of the owner's **Inboxes**. It relates to any number of **Opportunities**, including none.

**Conversation**:
The **Emails** of one email thread in one **Inbox**, both incoming and the owner's sent replies. It belongs to every **Opportunity** that one of its **Emails** relates to, and the owner reads it there in full.
_Avoid_: thread (fine in talk about mail headers, but the owner reads **Conversations**), correspondence.

**Lookalike**:
An **Email** that resembles interview mail but relates to no **Opportunity**, such as a job alert, a newsletter or an agency mailshot. It is kept as checked, with the reason.
_Avoid_: spam, irrelevant.

**Filtered email**:
An **Email** the cheap rules kept from the LLM, so it was never checked. Only its sender, subject and date are kept, with the rule that stopped it. The owner can send it on to be checked by hand.
_Avoid_: lookalike (a **Lookalike** was checked), spam, dropped.

**Stage**:
Where an **Opportunity** stands: Prospect, Applied, Screening, Interviewing, Offer, Rejected, Withdrawn or Ghosted. Screening is the first call with a recruiter or talent partner, whatever the invite calls it; Interviewing is the rounds after it with the hiring team. Rejected and Withdrawn are final; Ghosted reopens when a new **Email** arrives.

**Prospect**:
The **Stage** of an **Opportunity** started by outreach the owner has not yet acted on. Declining it makes it Withdrawn.
_Avoid_: lead, pitch.

**Stage change**:
A move of an **Opportunity** to a new **Stage**, with its date and the **Email** that caused it, or made by the owner by hand. The **Opportunity**'s history is the list of its **Stage changes**.

**Ghosted**:
The **Stage** an **Opportunity** moves to when its **Quiet period** runs out. A Prospect never becomes Ghosted, because it waits on the owner, not the other side.

**Quiet period**:
How long an **Opportunity** at a given **Stage** can go without hearing from the other side before it becomes Ghosted. Each open **Stage** has its own. It starts again on any incoming **Email** related to the **Opportunity**, on a **Stage change** made by the owner, and when a scheduled **Interview** takes place. The owner's own sent mail does not restart it. It pauses while the owner has an open Reply owed or Deadline **Follow-up**, and starts again when the last one closes, unless it closed only because it was too old when its **Inbox**'s **Backfill** read it.
_Avoid_: timeout, silence window.

**Follow-up**:
A step the owner owes on an **Opportunity**, with a kind, a due date, and where it came from: an **Email**, an **Interview**, or the owner by hand. The kinds are Reply owed, Deadline, Prep, Thank-you and Own. It closes as done or as not needed, by hand or because an **Email** shows it was done. When an open **Opportunity** past Prospect has no open **Follow-up** and no scheduled **Interview**, it is waiting on the other side, and its **Quiet period** is what counts down.
_Avoid_: task, to-do, next step (the card's next step can be an **Interview** too), "waiting on them" as a thing in its own right.

**Locked field**:
A field the owner has edited by hand. Only the owner changes it until they unlock it; anything read from an **Email** about it becomes a **Suggested change**.

**Suggested change**:
A change to a field that already has a value, read from an **Email** or left by a **Merge** where both sides had a different value, waiting for the owner. Empty fields are filled without one. Undoing the **Merge** removes those it left, and puts back the value of one the owner used.

**Flag**:
A mark on a change already made that the owner should check: one made from an **Email** because it was uncertain or consequential, a move to Ghosted when the **Quiet period** ran out, or a **Company profile** that may be the wrong company because it was looked up by name alone or its website matches none of the **Company**'s email domains, or an **Automatic merge**, or a proposed **Interview** folded into another because it looked like the same conversation. The Ghosted, **Company profile** and folded ones have no **Email**. The owner confirms or undoes it; undoing an **Automatic merge** splits the two apart again, undoing a fold splits the two **Interviews** apart for good, and undoing a **Company profile** clears it so the owner can give the right website.

**Merge**:
Combining two **Opportunities**, two **Companies**, two **Agencies** or two **Contacts** found to be the same. The owner merges any of them, and the tracker merges any of them on its own when it is sure (an **Automatic merge**). Nothing hanging off either is lost. The one that carries on keeps its own filled details and takes the other's where its own are empty; where both have a different value, the other's becomes a **Suggested change**, and a **Locked field** keeps the owner's value. An **Opportunity**'s **Stage** is always the one furthest along, and the **Opportunity** further along is the one that carries on, or the older one when both are at the same **Stage**. Every merge can be undone, whoever made it: undoing it splits the two apart again, the merged-away one gets back what it had, anything that arrived since stays on the one that carried on, and the pair is never merged automatically again, unless the owner later renames one of two **Companies** or **Agencies** to the other's name; undoing a merge of two **Companies** also undoes the merges of **Opportunities** it caused, and those pairs may merge again. The tracker avoids making a duplicate in the first place where it can, so a merge is for sameness that only shows later.
_Avoid_: combine, dedupe, link.

**Automatic merge**:
A **Merge** the tracker makes on its own because it is sure the two are the same. It is sure of two **Opportunities** only when an **Email** reveals the **Company** of one and that **Company** has exactly one other live **Opportunity**, whose **Role** title is similar or blank; or when two live **Opportunities** at one **Company** have the same **Role** title and the same **Agency** or none. It is sure of two **Companies** when their **Company profiles** give the same website or LinkedIn page, or one's **Company profile** gives a website that is one of the other's email domains (a **Company profile** with an open **Flag** counts only once the owner confirms it), or when the owner renames one to the other's name, and of two **Agencies** when the owner renames one to the other's name. It is sure of two **Contacts** when they have the same **Contact profile**, or the same full name and work for the same **Company** or **Agency**; never when both have a **Contact profile** and they differ. When any **Merge** of two **Companies**, the owner's too, leaves two **Opportunities** it is sure of, those merge too, each with its own **Flag**, and undoing the **Companies**' merge undoes theirs. It leaves a **Flag**, and undoing that **Flag** undoes the **Merge**.
_Avoid_: auto-dedupe, auto-link.

**Merge suggestion**:
A proposal that two **Opportunities**, **Companies**, **Agencies** or **Contacts** are the same, for the owner to merge or dismiss as not the same. The tracker makes one when it thinks two are the same but is not sure enough for an **Automatic merge**, for example two **Contacts** with only the same first name at one **Company**, or two **Opportunities** at one **Company** with similar **Role** titles.

**Review list**:
Where the owner sees every open **Flag**, **Suggested change** and **Merge suggestion**.
_Avoid_: queue, inbox (an **Inbox** is an email account).

**Demo**:
A made-up job search the owner can try before setting up: real **Companies**, but every **Opportunity**, **Contact** and **Email** is invented. It never reads mail. Setting up for real throws it away.
_Avoid_: sample data, sandbox, seed data.
