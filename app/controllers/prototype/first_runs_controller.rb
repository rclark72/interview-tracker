# PROTOTYPE, throwaway. Answers "how should first run look and behave?" for the map
# "Easy onboarding for newcomers" (ticket: First-run walkthrough screens).
#
# Three variants of first run, switchable via ?variant=A|B|C, on a dev-only route:
#   A  Wizard: a page of its own, one step at a time, help in a column beside the field.
#   B  Checklist: every step on one page, done ones folded, the open one expanded.
#   C  Drawer: the empty tracker behind, the walkthrough in a panel on its right.
#
# Nothing is saved and nothing is tested for real: every state comes from the URL, so each
# screen is a link. ?step= picks the screen, ?result= the outcome of a test, ?skipped= the
# steps skipped so far, ?later=1 the tracker after "Finish later".
module Prototype
  class FirstRunsController < ApplicationController
    layout "prototype"

    VARIANTS = { "A" => "Wizard", "B" => "Checklist", "C" => "Drawer over the tracker" }.freeze
    STEPS = {
      "zone" => "Time zone",
      "mail" => "Your mail and what it costs",
      "llm" => "LLM key",
      "inbox" => "First Inbox",
      "logos" => "Company logos",
      "finish" => "Finish"
    }.freeze
    SKIPPABLE = %w[llm logos].freeze
    SCREENS = %w[choose] + STEPS.keys + %w[demo]

    LLM_HELP = {
      "anthropic" => {
        name: "Anthropic", model: "Claude Haiku 5.5", cost: "about $1",
        steps: [
          [ "Sign in or create an account at", "platform.claude.com", "https://platform.claude.com/" ],
          [ "Buy credits under Settings, Billing. The API is prepaid: $5 lasts months.", "Open Billing", "https://platform.claude.com/settings/billing" ],
          [ "Open API keys and click Create key. Pick a single workspace as its scope, not Organization.", "Open API keys", "https://platform.claude.com/keys/api-keys" ],
          [ "Copy the key now. It is shown only once.", nil, nil ]
        ]
      },
      "openai" => {
        name: "OpenAI", model: "GPT-6 Luna", cost: "about $1",
        steps: [
          [ "Sign in at", "platform.openai.com", "https://platform.openai.com/" ],
          [ "Add payment details and buy the $5 minimum. Auto-reload is on by default; turn it off if you like.", "Open Billing", "https://platform.openai.com/account/billing/overview" ],
          [ "Create a new secret key.", "Open API keys", "https://platform.openai.com/api-keys" ],
          [ "Copy the key now. It is shown only once.", nil, nil ]
        ]
      },
      "gemini" => {
        name: "Gemini", model: "Gemini 3.5 Flash-Lite", cost: "about $3",
        steps: [
          [ "Sign in to Google AI Studio and click Create API key.", "Open AI Studio keys", "https://aistudio.google.com/apikey" ],
          [ "Reading your mail works on the free tier. Company profiles search the web, which needs billing: prepay $5 on the key's project.", nil, nil ],
          [ "Copy the key.", nil, nil ]
        ]
      }
    }.freeze

    INBOX_HELP = {
      "gmail" => {
        name: "Gmail",
        warning: "Work and school Google accounts often block app passwords, and only your admin can change that. " \
                 "Accounts that sign in only with a security key, or use Advanced Protection, have no App passwords page.",
        steps: [
          [ "Turn on 2-Step Verification, if it isn't already.", "Open 2-Step Verification", "https://myaccount.google.com/signinoptions/two-step-verification" ],
          [ "Create an app password. Name it Interview tracker.", "Open App passwords", "https://myaccount.google.com/apppasswords" ],
          [ "Paste the 16-character code here. Spaces don't matter.", nil, nil ]
        ],
        after: "Changing your Google password cancels every app password. You'd paste a new one here.",
        refused: "Gmail refused the login. Most likely the app password was mistyped or has been cancelled. " \
                 "If this is a work or school account, your Google admin may block app passwords: ask them, or use another Inbox."
      },
      "fastmail" => {
        name: "Fastmail",
        warning: "Fastmail Basic plans can't read mail over IMAP, so they can't be an Inbox here.",
        steps: [
          [ "Open Settings, Privacy & Security, then Manage app passwords and access.", "Open Privacy & Security", "https://app.fastmail.com/settings/security" ],
          [ "Click New app password and keep the access as Mail, Contacts & Calendars.", nil, nil ],
          [ "Paste it here and test it before you click Done on Fastmail.", nil, nil ]
        ],
        after: nil,
        refused: "Fastmail refused the login. Check you pasted the app password, not your Fastmail password. " \
                 "Basic plans can't do this: upgrade, or use another Inbox."
      }
    }.freeze

    LLM_RESULTS = %w[none ok no_search wrong_key no_credits rate_limit].freeze
    INBOX_RESULTS = %w[none ok refused].freeze
    LOGO_RESULTS = %w[none ok rejected].freeze

    helper_method :proto_path, :step_status, :step_number, :next_step, :prev_step

    def show
      @variant = VARIANTS.key?(params[:variant]) ? params[:variant] : "A"
      @screen = SCREENS.include?(params[:step]) ? params[:step] : "choose"
      @result = params[:result].presence || "none"
      @llm = LLM_HELP.key?(params[:llm]) ? params[:llm] : "anthropic"
      @inbox = INBOX_HELP.key?(params[:inbox]) ? params[:inbox] : "gmail"
      @skipped = params[:skipped].to_s.split(",") & SKIPPABLE
      @inbox_connected = params[:no_inbox] != "1"
      @later = params[:later] == "1"
      @started = params[:started] == "1"
    end

    private

    # A link to this prototype, keeping the variant and choices, changing what's given.
    def proto_path(**changes)
      kept = { variant: @variant, step: @screen, llm: @llm, inbox: @inbox,
               skipped: @skipped.join(","), no_inbox: (@inbox_connected ? nil : "1") }
      prototype_first_run_path(kept.merge(result: nil, later: nil, started: nil).merge(changes).compact_blank)
    end

    def next_step(step = @screen) = STEPS.keys[STEPS.keys.index(step) + 1]
    def prev_step(step = @screen) = (index = STEPS.keys.index(step)).zero? ? "choose" : STEPS.keys[index - 1]

    def step_number(step) = STEPS.keys.index(step) + 1

    # done, skipped, now or todo: every step before the open one counts as done or skipped.
    def step_status(step)
      return "todo" if @screen == "choose"
      return "now" if step == @screen
      return "skipped" if @skipped.include?(step)
      return "done" if @screen == "demo" || STEPS.keys.index(step) < (STEPS.keys.index(@screen) || 0)
      "todo"
    end
  end
end
