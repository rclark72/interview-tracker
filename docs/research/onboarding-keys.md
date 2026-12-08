# Where newcomers find each key today

Research for [#104](https://github.com/rclark72/interview-tracker/issues/104). Checked 2026-12-08 against the providers' own pages (fetched copies dated 2026-10-28 to 2026-12-08). Provider UIs change often; anything below marked *unverified* could not be traced to a first-party page.

The app asks for six credentials on Settings (`app/views/settings/show.html.erb`):

| Credential | Where the app uses it | Does the app test it? |
|---|---|---|
| Gmail app password | `Inbox` provider `gmail`, IMAP `imap.gmail.com:993`, reads `[Gmail]/All Mail` | Yes: **Test connection** (`InboxConnectionTest`) |
| Fastmail app password | `Inbox` provider `fastmail`, IMAP `imap.fastmail.com:993`, reads `INBOX` and `Sent` | Yes: **Test connection** |
| Anthropic API key | `claude-haiku-5-5` | No. The first failure shows up on an Extraction or a Company profile |
| OpenAI API key | `gpt-6-luna` | No, same |
| Gemini API key | `gemini-3.5-flash-lite`, `gemini-3.1-flash-lite` | No, same |
| Brandfetch client ID | Logos hotlinked as `https://cdn.brandfetch.io/domain/<domain>?c=<id>` (`HomeHelper#logo_url`) | No. A bad ID just shows initials |

## How the app reports a missed step

**Inboxes.** `Imap::Session.open` logs in with `Net::IMAP#login`. If the server answers `NO`, the app raises `LoginRefused` with the server's own text, marks the Inbox `failing`, and stops polling it until a new password is saved. The Settings flash then reads `"Gmail refused the login: <server text>"`. TLS, DNS and timeout errors show as `"Couldn't check Gmail: <message>"` and leave the status unchanged. A blank password gives `"No app password is saved"`. Spaces are stripped from the password before it is saved (`Inbox` normalizes `app_password`), so a key pasted as `abcd efgh ijkl mnop` works.

**LLM keys.** Nothing checks a key when it is saved (`Settings::LlmsController` only saves it). The first real call goes through `LlmClient#call`. Any `RubyLLM::Error` or Faraday error turns into `LlmClient::Failed` with the message `"<ErrorClass>: <message>"`. That message is then stored:
- on the `Extraction` row (`error`) by `ExtractionCall`, so Emails show as failed extraction;
- on `CompanyProfile#failure_reason` after 3 attempts, as `"The lookup failed 3 times. Last error: …"` (`LookUpCompanyProfileJob`).

With no key saved for the selected model's provider, extraction never starts: `Setting#llm_ready?` is false, Emails wait as unprocessed, and a profile lookup fails with `"No LLM key is saved yet (no <Provider> key is saved). Save one in Settings, then look it up again."`

ruby_llm maps HTTP status to error classes as follows: 400 `BadRequestError`, 401 `UnauthorizedError`, 402 `PaymentRequiredError`, 403 `ForbiddenError`, 429 `RateLimitError`, 500 `ServerError`, 408/502–504/520–524 `ServiceUnavailableError`, 529 `OverloadedError` ([ruby_llm `error.rb`, main](https://github.com/crmne/ruby_llm/blob/main/lib/ruby_llm/error.rb)). The lockfile pins 2.2.3, and that tag's source could not be read from this session, so treat the mapping as *very likely, not verified for 2.2.3*. On main, redacted messages read `"<Provider> returned HTTP <status> (<code>)"`. Unredacted ones are `"message: provider_message"`.

The tables below give each provider's documented status and code, and the class you should expect next to it.

---

## 1. Gmail app password

**Deep links**
- Turn on 2-Step Verification: <https://myaccount.google.com/signinoptions/two-step-verification>
- Create the app password: <https://myaccount.google.com/apppasswords>

**Steps as Google words them today**

A. Turn on 2-Step Verification ([Google: Turn on 2-Step Verification](https://support.google.com/accounts/answer/185839)):
1. Open your Google Account (<https://myaccount.google.com/>).
2. Tap **Security & sign-in**.
3. Under "How you sign in to Google," select **Turn on 2-Step Verification**.
4. Follow the on-screen steps.

B. Create the app password ([Google: Sign in with app passwords](https://support.google.com/accounts/answer/185833)):
1. Go to **Create and manage your app passwords** (<https://myaccount.google.com/apppasswords>). Sign in if asked.
2. Name it (for example "Interview tracker") and create it. *Unverified:* Google's page has no numbered steps past the link. In today's UI you type a name, click **Create**, and get a 16-character code shown once in four groups.
3. Paste it into Settings → Inboxes → App password. The address is the full Gmail address.

**Gotchas**
- "To create an app password, you need 2-Step Verification on your Google Account." Without it the apppasswords page offers no option ([185833](https://support.google.com/accounts/answer/185833)).
- Google lists three reasons the option is missing even with 2SV on: 2SV is set up only for security keys, the account belongs to work, school or another organization, or the account has **Advanced Protection** ([185833](https://support.google.com/accounts/answer/185833)).
- **Changing the Google password revokes every app password** ([185833](https://support.google.com/accounts/answer/185833)). The Inbox then goes `failing` and needs a new one.
- There is no IMAP switch to turn on any more: "Starting January 2025 … IMAP access is always turned on in Gmail" for personal accounts ([Google: Add Gmail to another email client](https://support.google.com/mail/answer/7126229?hl=en)).
- Google calls app passwords "not recommended and … unnecessary in most cases" (meaning when OAuth is available). The app supports only app passwords.

**Workspace (work or school) accounts**
- Since May 1, 2025, Workspace accounts no longer support apps that sign in with a username and password alone. "You must use OAuth" ([Workspace: Recommendations for setting up IMAP](https://knowledge.workspace.google.com/admin/sync/recommendations-for-setting-up-imap?hl=en); timeline in [Workspace Updates blog, Sept 2023, updated Apr 2025](https://workspaceupdates.googleblog.com/2023/09/winding-down-google-sync-and-less-secure-apps-support.html)).
- Google's admin docs still describe app passwords as a way to use legacy apps under 2SV. But "Enforcing security keys disables app passwords," and an admin can't require security keys and allow app passwords at once ([Workspace: How 2SV works with legacy apps](https://knowledge.workspace.google.com/admin/security/how-2-step-verification-works-with-legacy-apps)).
- Admins can turn IMAP off (Apps → Google Workspace → Gmail → End User Access). Then "Users can't get their email with POP or IMAP email clients," and the sign-in fails ([Workspace: Turn POP and IMAP on or off](https://knowledge.workspace.google.com/admin/sync/turn-pop-and-imap-on-or-off-for-users)). Changes can take up to 24 hours.
- In practice: if the newcomer's Workspace admin has enforced security keys, disallowed 2SV enrollment, or disabled IMAP, **this app can't read that mailbox**, and only the admin can change it. The walkthrough should say so plainly and point them to the admin. Forwarding that mail to a personal Gmail is an option, but this research didn't check whether it fits the app's sent-mail detection.

**Error the app would show** (server text after `NO`, prefixed `Gmail refused the login:`)
- Wrong or revoked app password: `[AUTHENTICATIONFAILED] Invalid credentials (Failure)`. Google's help names "Invalid credentials" and "Username and password not accepted" ([7126229](https://support.google.com/mail/answer/7126229?hl=en)). The exact bracketed form comes from vendor logs ([Atlassian KB](https://support.atlassian.com/jira/kb/unable-to-connect-to-the-mail-server-due-to-google-2-step-verification/)).
- Regular Google password on a 2SV account: Gmail answers with an `[ALERT]` (`Application-specific password required: …` or `Please log in via your web browser …`). This text was seen in third-party logs (Atlassian KB above) and is *unverified* on a Google page.
- IMAP disabled by a Workspace admin: the login fails (Workspace page above). Exact text *unverified*.

## 2. Fastmail app password

**Deep link:** <https://app.fastmail.com/settings/security> (Settings → Privacy & Security)

**Steps** ([Fastmail: App passwords](https://www.fastmail.help/hc/en-us/articles/360058752854))
1. Log in to Fastmail on the web and open **Settings → Privacy & Security**.
2. Under "Connected apps & API tokens," click **Manage app passwords and access**.
3. Click **New app password**. A "Verify it's you" prompt may ask for your password. Enter it and click **Continue**.
4. Name it (a preset or **Custom…**).
5. Choose the **access** scope (below).
6. Click **Generate password**. The password appears on the next page. Copy it, paste it into the app, and run **Test connection** *before* clicking **Done**. Fastmail asks you to make sure the app works before you click Done.

**Scope IMAP needs:** the default, **"Mail, Contacts & Calendars"**, which covers "your mail (IMAP/POP/SMTP), contacts (CardDAV), and calendars (CalDAV)." Don't pick **Files (WebDAV)**; that one is for Files only ([360058752854](https://www.fastmail.help/hc/en-us/articles/360058752854)). *Unverified:* the scope list may include a narrower mail-only option. If so, it also works, because the app only reads over IMAP.

**Gotchas**
- **Basic plan can't do this.** "Users on a Basic plan will not be able to use Fastmail on third-party mail clients or create app passwords," and "Basic plans do not include access to IMAP" ([360058752854](https://www.fastmail.help/hc/en-us/articles/360058752854); [Server names and ports](https://www.fastmail.help/hc/en-us/articles/1500000278342)).
- Your regular Fastmail password never works for IMAP: "You cannot use your regular Fastmail password" ([1500000278342](https://www.fastmail.help/hc/en-us/articles/1500000278342)).
- The username is the full address, including the domain. App passwords are 16 characters, and spaces and capitals don't matter.
- The app reads mailboxes named `INBOX` and `Sent`. If an account's sent folder has another name, the connection test fails when it opens that mailbox. *Unverified* whether any Fastmail account still lacks `Sent`.

**Error the app would show:** `Fastmail refused the login: <server text>` for a wrong password, regular password or Basic plan. Fastmail's exact `NO` text is *unverified* (likely `[AUTHENTICATIONFAILED] …`).

## 3. Anthropic API key (`claude-haiku-5-5`)

**Deep links**
- Keys: <https://platform.claude.com/keys/api-keys>
- Billing: <https://platform.claude.com/settings/billing>

The Console moved from console.anthropic.com to platform.claude.com, and support moved to support.claude.com. Old links redirect.

**Steps** ([Get your Claude API key](https://platform.claude.com/docs/en/get-api-key))
1. Sign in or create an account at <https://platform.claude.com/>.
2. Open the **API keys** page.
3. Click **Create key**. If the dialog offers other ways to connect first, click **Somewhere else** or **Continue with an API key**. Name the key and choose:
   - **Expires** (can't be changed later);
   - **Linked account**: your name **(you)** for a personal key (don't pick "Not linked", which is a legacy key);
   - **Scope**: a single workspace. Choosing **Organization** makes every request need an `anthropic-workspace-id` header, which the app doesn't send.
4. Copy the key. "The Console shows the full key only once."

**Billing first?** **Yes.** "Claude API and playground usage is billed through prepaid usage credits … Buy credits before you use the API," and when credits run out "you can no longer call the API … until you add more" ([Claude Help: pay for API usage](https://support.claude.com/en/articles/8977456-how-do-i-pay-for-my-api-usage)). To buy: Billing page → **Buy credits** → enter an amount → confirm (needs an Admin or Billing role). Credits are available immediately, expire after a year, and aren't refundable. Max, Ultra and Team plans include monthly API credits, but only after the Console org is linked to the plan. A Claude.ai chat subscription alone doesn't fund the API.

**Model:** `claude-haiku-5-5` is the active model on the Claude API ($0.10 / $0.50 per MTok up to 100k-token prompts) ([Haiku 5.5 overview](https://platform.claude.com/docs/en/models/haiku-5-5/overview)). It needs no special access.

**Gotchas**
- Company profiles use the web search tool. It's on by default, but an org admin can turn it off at <https://platform.claude.com/settings/capabilities>. Then a request with the tool fails with 400 `invalid_request_error` "web search is not enabled". Searches cost $10 per 1,000 ([Web search tool](https://platform.claude.com/docs/en/agents-and-tools/tool-use/web-search-tool)).
- If **Create key** is missing or disabled, your role may not allow it, or an admin turned key creation off.

**Errors** ([Claude API errors](https://platform.claude.com/docs/en/api/errors))

| Missed step | HTTP / type | Expected in the app |
|---|---|---|
| Wrong or typo'd key | 401 `authentication_error` | `RubyLLM::UnauthorizedError: …` |
| No credits | 402 `billing_error`. Some accounts report 400 `invalid_request_error` "Your credit balance is too low…" (*unverified* on a first-party page) | `PaymentRequiredError` (or `BadRequestError`) |
| Key lacks permission | 403 `permission_error` | `ForbiddenError` |
| Spend cap reached | 429 `rate_limit_error`, `error_code: enforced_spend_limit_reached` | `RateLimitError` |
| Web search disabled by admin | 400 `invalid_request_error` | `BadRequestError` (Company profiles only) |

## 4. OpenAI API key (`gpt-6-luna`)

**Deep links**
- Keys: <https://platform.openai.com/api-keys>
- Billing: <https://platform.openai.com/account/billing/overview>
- Limits: <https://platform.openai.com/settings/organization/limits>

**Steps** ([Developer quickstart](https://developers.openai.com/api/docs/quickstart.md))
1. Sign in at platform.openai.com.
2. **Create an API key** in the dashboard (API keys page) and store it somewhere safe.
3. Add credits ([Help: set up prepaid billing](https://help.openai.com/en/articles/8264644-how-can-i-set-up-prepaid-billing)):
   1. Open platform.openai.com/account/billing.
   2. Select **Add payment details** and pay.
   3. Choose an initial credit amount (**minimum $5**, default $10).
   4. Review auto-reload. It is **on by default**; set the threshold and amounts or turn it off.
   5. Confirm. The balance "may take a few minutes" to update.

**Billing first?** **In practice, yes.** The quickstart allows "a free test API request" and suggests adding credits to keep building. But `gpt-6-luna`'s model page lists rate limits only for **Build** ($5 total purchased), **Launch** ($100) and **Grow** ($500), with no Free row ([gpt-6-luna](https://developers.openai.com/api/docs/models/gpt-6-luna.md); [usage tiers](https://developers.openai.com/api/docs/guides/rate-limits/usage-tiers)). OpenAI notes that "Model access and rate limits are separate," so whether Free-tier keys can call Luna at all isn't stated. The walkthrough should tell newcomers to buy the $5 minimum. OpenAI now has three paid tiers (Build/Launch/Grow) instead of five numbered tiers.

**Errors** ([Error codes](https://developers.openai.com/api/docs/guides/error-codes.md))

| Missed step | HTTP / code | Expected in the app |
|---|---|---|
| Wrong key | 401 "Incorrect API key provided" | `UnauthorizedError` |
| Account not in an organization | 401 "You must be a member of an organization to use the API" | `UnauthorizedError` |
| No credits | 429 `credit_balance_exhausted` ("Your organization has no prepaid credits remaining") | `RateLimitError`. It **looks like a rate limit, but it's billing**, and retries won't help |
| Spend limit (org, project or key) | 429 `organization_spend_limit_exceeded` / `project_spend_limit_exceeded` / `api_key_spend_limit_exceeded` | `RateLimitError` |
| Unsupported country | 403 | `ForbiddenError` |

## 5. Gemini API key (`gemini-3.5-flash-lite`, `gemini-3.1-flash-lite`)

**Deep links**
- Keys: <https://aistudio.google.com/apikey> (also reachable at `/api-keys`)
- Projects and billing: <https://aistudio.google.com/projects>

**Steps** ([Using Gemini API keys](https://ai.google.dev/gemini-api/docs/api-key))
1. Sign in to Google AI Studio and accept the Terms of Service. New users get a default Cloud project and key automatically.
2. On the API Keys page, click **Create API key** and copy it.
3. If you already use Google Cloud, import your project first: Dashboard → Projects → **Import projects** → select it → **Import**.

**Billing first?** **No for extraction, yes for Company profiles.** Both Flash-Lite models are "Free of charge" on the Free Tier for input and output. But **Grounding with Google Search is "Not available" on the Free Tier** ([Gemini pricing](https://ai.google.dev/pricing)), and Company profile lookups ask the model to search the web. Paid prices are 3.5 Flash-Lite at $0.30 / $2.50 and 3.1 Flash-Lite at $0.25 / $1.50, matching `LLM_MODELS`. On the Free Tier, prompts may be used to improve Google products. The Paid tier says they are not ([Billing](https://ai.google.dev/gemini-api/docs/billing?hl=en)).

To upgrade ([Billing](https://ai.google.dev/gemini-api/docs/billing?hl=en)):
1. Go to the API keys or Projects page in AI Studio.
2. Click **Set up billing** under *Billing Tier*.
3. Choose your country and a billing account and payment method.
4. **Prepay at least $5** (maximum $5,000). New users default to Prepay, and since March 23, 2026 new users may be required to use it.

**Gotchas (new in 2026)**
- Since May 28, 2026, keys created in AI Studio are **auth keys** bound to a service account. Creating one needs IAM permissions such as Project Editor. That only matters in imported Cloud projects.
- **Unrestricted standard keys are rejected** by the Gemini API. Keys dormant since May 7, 2026 show a **Blocked** tag. Fix: create a new key ([api-key](https://ai.google.dev/gemini-api/docs/api-key)).
- When the prepaid balance hits $0, **every key in linked projects stops at once** with HTTP 402.
- Free Tier eligibility is decided per Cloud project. A 403 "free tier not available" isn't fixed by a new key in the same project; you need billing ([Troubleshooting](https://aistudio.google.com/docs/troubleshooting)).

**Errors** ([API errors](https://aistudio.google.com/docs/api-errors))

| Missed step | HTTP / code | Expected in the app |
|---|---|---|
| Wrong, expired or rejected key | 401 `authentication` (the classic Gemini endpoint has long returned 400 "API key not valid"; *unverified* which one ruby_llm's endpoint gets) | `UnauthorizedError` / `BadRequestError` |
| Prepay balance is zero | 402 `payment_required` | `PaymentRequiredError` |
| Free tier unavailable, leaked or blocked key, or unpaid balance | 403 `permission_denied` | `ForbiddenError` |
| Free-tier rate or daily quota exceeded | 429 `rate_limit_exceeded` / `quota_exceeded` | `RateLimitError` |
| Search grounding on Free Tier | not documented which code | Company profile `failure_reason` after 3 tries |

## 6. Brandfetch client ID

**Deep links**
- Sign up: <https://developers.brandfetch.com/register>
- Overview: <https://brandfetch.com/developers> (this is what the app's Settings text links to; its "Get started free" goes to the register page)

**Steps** ([Logo API overview](https://docs.brandfetch.com/logo-api/overview.md))
1. Register free at the Developer Portal. Today the register page shows only **Continue with Google**, with no email or password form.
2. Open the developer dashboard and **copy** the client ID. Brandfetch warns that retyping it is the usual cause of `client_id_invalid_signature`.
3. Paste it into Settings → Company logos and save.

**Billing?** No. The Logo API is free up to 1,000,000 requests a month ("soft" limit), with no attribution needed, and 1,000 requests per 5 minutes per IP ([Logo API overview](https://docs.brandfetch.com/logo-api/overview.md); [guidelines](https://docs.brandfetch.com/logo-api/guidelines.md)).

**Gotchas**
- Logos must be hotlinked in `<img>` tags with a `Referer`. The app does both (`image_tag … referrerpolicy: "origin"`), which fits the allowed policies. Programmatic fetching or caching isn't allowed. The docs don't say whether `localhost` referers are accepted (*unverified*).
- The app never calls Brandfetch from the server, so nothing in Rails logs a bad ID.

**What a missed step looks like:** the logo fails to load, and `logo_controller.js` drops it and shows the Company's initials. That looks exactly like having no ID. To diagnose, open the image URL in the browser's network tab and check the `x-bf-error` header:
- no `?c=`: 302 `client_id_required`;
- wrong ID: 403 `client_id_invalid_signature`;
- disallowed referer: 302 `hotlink_blocked`;
- heavy overuse: 429 `quota_exceeded`.

---

## Summary for the walkthrough writer

- **Gmail:** turn on 2SV first, then create an app password at myaccount.google.com/apppasswords. Workspace accounts often can't (security-key enforcement, admin policy, IMAP off) and need their admin. A password change revokes the app password.
- **Fastmail:** needs a paid (non-Basic) plan. Create the password at Settings → Privacy & Security → Manage app passwords and access, keeping the default "Mail, Contacts & Calendars" scope.
- **Anthropic:** prepaid credits are required. The key is shown once, and its scope must be a single workspace.
- **OpenAI:** buy at least $5 in credits (Build tier). A missing balance surfaces as a 429 `credit_balance_exhausted`, not as a billing error.
- **Gemini:** the free tier covers extraction but not search grounding, so Company profiles need billing (prepay at least $5). Old unrestricted or dormant keys are rejected.
- **Brandfetch:** free, sign in with Google, copy the client ID. A bad ID silently shows initials.
- **The app can't tell newcomers when an LLM key is wrong** until an Extraction or profile lookup fails, because there is no "Test key" for LLMs. Worth noting in the walkthrough, or as a follow-up feature.
