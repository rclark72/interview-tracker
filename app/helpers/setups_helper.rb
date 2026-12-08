# The setup checklist's copy (onboarding spec, section 4): each step's purpose line and summary,
# and the "Where do I find this?" help per provider. Wording is the prototype's
# (claude/project-thread-3qgtab at 9f8e53f, Prototype::FirstRunsController LLM_HELP and
# INBOX_HELP, app/views/prototype/first_runs/_intro.html.erb) with #113's changes.
module SetupsHelper
  # Finish has no intro line now that its summary is gone (#113).
  SETUP_INTROS = {
    "time_zone" => "Every date and time in the tracker is shown in this zone.",
    "mail" => "Before you connect anything, here is what happens to your mail and what it costs you.",
    "llm" => "An LLM reads each email that gets past the filter and spots interviews, offers and deadlines. " \
             "You pay the provider directly, on your own key.",
    "inbox" => "The Inbox your job search happens in. It's read with an app password, never your real password.",
    "logos" => "Brandfetch's free Logo API puts each Company's logo on its cards."
  }.freeze

  # Each help step is [text, link text, link]. Sources for the links: #113, and the research on
  # claude/project-thread-aqmnwy at 9be34e4, docs/research/onboarding-keys.md. The model and its
  # two-month cost is #113's measured figure (#107), also shown in the mail step's table; the
  # model is Setting.setup_model_for the provider.
  LLM_HELP = {
    "anthropic" => {
      cost: "about $1.60",
      steps: [
        [ "Sign in or create an account at", "platform.claude.com", "https://platform.claude.com/" ],
        [ "Buy credits under Settings, Billing. The API is prepaid: $5 lasts months.", "Open Billing", "https://platform.claude.com/settings/billing" ],
        [ "Open API keys and click Create key. Pick a single workspace as its scope, not Organization.", "Open API keys", "https://platform.claude.com/keys/api-keys" ],
        [ "Copy the key now. It is shown only once." ]
      ]
    },
    "openai" => {
      cost: "about $1.60",
      steps: [
        [ "Sign in at", "platform.openai.com", "https://platform.openai.com/" ],
        [ "Add payment details and buy the $5 minimum. Auto-reload is on by default; turn it off if you like.", "Open Billing", "https://platform.openai.com/account/billing/overview" ],
        [ "Create a new secret key.", "Open API keys", "https://platform.openai.com/api-keys" ],
        [ "Copy the key now. It is shown only once." ]
      ]
    },
    "gemini" => {
      cost: "about $3",
      steps: [
        [ "Sign in to Google AI Studio and click Create API key.", "Open AI Studio keys", "https://aistudio.google.com/apikey" ],
        [ "Reading your mail works on the free tier. Company profiles search the web, which needs billing: prepay $5 on the key's project." ],
        [ "Copy the key." ]
      ],
      # https://ai.google.dev/terms: unpaid use may be read by human reviewers (#113).
      after: "On the free tier, Google may use and have reviewers read the emails sent through this key; billing stops that."
    }
  }.freeze

  # Every provider in Inbox::PROVIDERS. Gmail and Fastmail are the prototype's; Yahoo, AOL, iCloud
  # and Zoho are #113's, from each provider's own help: https://help.yahoo.com/kb/SLN15241.html,
  # https://help.aol.com/articles/Create-and-manage-app-password, https://support.apple.com/102654,
  # and Zoho's app_password_url. Proton Mail and Other keep their note and link from
  # Inbox::PROVIDERS, as Settings shows them.
  INBOX_HELP = {
    "gmail" => {
      steps: [
        [ "Turn on 2-Step Verification, if it isn't already.", "Open 2-Step Verification", "https://myaccount.google.com/signinoptions/two-step-verification" ],
        [ "Create an app password. Name it Interview tracker.", "Open App passwords", "https://myaccount.google.com/apppasswords" ],
        [ "Paste the 16-character code here. Spaces don't matter." ]
      ],
      after: "Changing your Google password cancels every app password. You'd paste a new one here."
    },
    "fastmail" => {
      steps: [
        [ "Open Settings, Privacy & Security, then Manage app passwords and access.", "Open Privacy & Security", "https://app.fastmail.com/settings/security" ],
        [ "Click New app password and keep the access as Mail, Contacts & Calendars." ],
        [ "Paste it here and test it before you click Done on Fastmail." ]
      ]
    },
    "yahoo" => {
      steps: [
        [ "Turn on 2-Step Verification, then open Account Security, External connections, Create app password.",
          "Open Account Security", "https://login.yahoo.com/account/security" ],
        [ "Paste the app password here." ]
      ],
      after: "Use a browser that has been signed in to Yahoo for a few days, not Incognito."
    },
    "aol" => {
      steps: [
        [ "Turn on 2-Step Verification, then open Account Security, External connections, Create app password.",
          "Open Account Security", "https://login.aol.com/account/security" ],
        [ "Paste the app password here." ]
      ]
    },
    "icloud" => {
      steps: [
        [ "Turn on two-factor authentication, then at account.apple.com open Sign-In and Security, App-Specific Passwords.",
          "Open account.apple.com", "https://account.apple.com/" ],
        [ "Paste the app-specific password here." ]
      ]
    },
    "zoho" => {
      steps: [
        [ "Turn on IMAP access in Zoho Mail settings; with two-factor on, create an Application-Specific Password in Zoho Accounts, Security.",
          "How Zoho app passwords work", Inbox::PROVIDERS.dig("zoho", :app_password_url) ],
        [ "Paste the password here." ]
      ]
    },
    "proton" => { steps: [ [ Inbox::PROVIDERS.dig("proton", :note), "How Bridge works", Inbox::PROVIDERS.dig("proton", :app_password_url) ] ] },
    "other" => { steps: [ [ Inbox::PROVIDERS.dig("other", :note) ] ] }
  }.freeze

  BRANDFETCH_HELP = [
    [ "Register for free (Continue with Google works).", "Open Brandfetch", "https://developers.brandfetch.com/register" ],
    [ "Copy the client ID from the dashboard. It's free for up to a million logos a month." ]
  ].freeze

  def setup_intro(step) = SETUP_INTROS[step]

  # done, skipped, now or not_yet, for the step on the checklist.
  def setup_step_status(setting, step)
    step == setting.open_setup_step ? "now" : setting.setup_step_state(step)
  end

  def setup_step_number(step) = Setting::SETUP_STEPS.keys.index(step) + 1

  # The step before, for Back; none before the first.
  def previous_setup_step(step)
    index = Setting::SETUP_STEPS.keys.index(step)
    Setting::SETUP_STEPS.keys[index - 1] if index.positive?
  end

  # The one line a done step folds to. A key that failed its test is kept and can be continued
  # past, and only an Inbox keeps its test's outcome, so keys say saved rather than works.
  def setup_step_summary(setting, step)
    case step
    when "time_zone" then setting.time_zone
    when "mail" then "Read"
    when "llm" then setting.llm_key_saved? ? "#{Setting::LLM_PROVIDERS.fetch(setting.llm_provider)} key saved" : "No key saved"
    when "inbox" then Inbox.last_added&.then { "#{_1.address} #{_1.connected? ? "connected" : "not connected"}" } || "No Inbox added"
    when "logos" then setting.brandfetch_client_id.present? ? "Client ID saved" : "No client ID saved"
    end
  end

  def setup_help_steps(steps)
    tag.ol(class: "setup-help-steps") do
      safe_join(steps.map do |text, link, url|
        tag.li { safe_join([ text, (link_to(link, url, target: "_blank", rel: "noopener") if link) ].compact, " ") }
      end)
    end
  end
end
