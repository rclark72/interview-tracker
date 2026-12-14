# Anthropic only, for now

The release one, onboarding and contact profiles specs let the owner pick one of three LLM
providers (Anthropic, OpenAI or Gemini), each with its own key, cheap model and stronger model.
The tracker now uses only Anthropic: Claude Haiku 5.5 reads the mail and Claude Sonnet 5.5 writes
Interviewer briefs and web findings, both with one Anthropic key, and there is no provider or model
to pick. Each extra provider brought its own error codes, billing rules and web-search limits (a
free Gemini key couldn't search, so an LLM key had a "can't search" state only Gemini reached), plus
its own setup steps, key test and fixtures. All of that was worth carrying only if the owner ever
used it, and the owner uses Anthropic. Where the specs name the other providers, this ADR overrides
them.

The code stays shaped by provider (settings, key status and the stronger model are still looked up
by provider name, with one entry each), so a provider can come back by adding entries and its error
handling rather than rebuilding the seam. `docs/research/onboarding-keys.md` keeps the OpenAI and
Gemini research for that day.

## Considered Options

- **Keep all three providers**: dropped. Unused code paths with their own failure modes, and a
  provider picker in setup that only adds a decision.
- **Remove the provider seam entirely**: rejected for now. It would make the code a little simpler
  but make bringing a provider back a redesign.

## Consequences

- Records that name an OpenAI or Gemini model (cached extraction answers, Company profiles,
  Interviewer briefs) are kept as history. Replay can no longer run those models.
- The OpenAI and Gemini key columns and their status columns are dropped; the "can't search" state
  of an LLM key is gone, while whether the key's search worked (yes or not known yet) stays.
