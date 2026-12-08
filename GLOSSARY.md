# Interview Tracker

Follows the owner's job search: which **Opportunities** are open, where each stands, and who is involved, all inferred from email.

## Language

**Opportunity**:
The owner's candidacy for one **Role** at one **Company**. The main thing the tracker follows. It can start before any **Interview** exists, for example when a recruiter first reaches out, and its **Company** may be unknown until an **Agency** reveals it. Reapplying after it closes starts a new **Opportunity**. Two **Opportunities** found to be the same are merged by the owner, never automatically.
_Avoid_: application (clashes with the framework's own Application), job, lead.

**Company**:
The organization that would employ the owner. Recognised by its own email domains, never by an applicant tracking system's or a personal mail domain.
_Avoid_: employer, client (when an **Agency** says "client" it means a **Company**).

**Agency**:
An organization that places the owner with a **Company** but would not employ them. An **Opportunity** can come via an **Agency**.
_Avoid_: recruiter (that is a **Contact**), company.

**Role**:
The description of the position an **Opportunity** is for: title, level, location. It belongs to its **Opportunity** and can change without starting a new one.
_Avoid_: job listing (that is a published posting, out of scope for now).

**Contact**:
A person the owner deals with, recognised by their email addresses, or by name alone when no address is known yet. Works for a **Company** or an **Agency**, which can change over time.

**Participant**:
A **Contact**'s part in one **Opportunity**: recruiter, hiring manager or interviewer.
_Avoid_: role (that is the **Role**).

**Interview**:
One conversation within an **Opportunity**, with a time, a kind (phone screen, technical, onsite, other), its **Contacts**, and a status (proposed, scheduled, cancelled, done). A proposed **Interview** has no time yet. A reschedule moves the same **Interview**.
_Avoid_: using "interview" for the whole process; that is the **Opportunity**.

**Email**:
A message from one of the owner's inboxes. It relates to any number of **Opportunities**, including none.

**Stage**:
Where an **Opportunity** stands: Prospect, Applied, Screening, Interviewing, Offer, Rejected, Withdrawn or Ghosted. Rejected and Withdrawn are final; Ghosted reopens when a new **Email** arrives.

**Prospect**:
The **Stage** of an **Opportunity** started by outreach the owner has not yet acted on. Declining it makes it Withdrawn.
_Avoid_: lead, pitch.

**Stage change**:
A move of an **Opportunity** to a new **Stage**, with its date and the **Email** that caused it, or made by the owner by hand. The **Opportunity**'s history is the list of its **Stage changes**.

**Ghosted**:
The **Stage** an **Opportunity** moves to after a quiet period with no **Email** from its **Company** or **Agency**.
