# 143 · Diagnostics and reasoning trials for online agents

## Goal

Offer useful setup checks from Details for installed online agents, starting
with Codex, Claude Code and Antigravity. Use local observations and separate
them from an optional, user-approved one-question trial.

## Routes and UI

Use agents.details with actions.verify_effort for compatible Linux agents.
Extend agents.action_preview with optional effort for verify only. Echo a
requested preset in the review. Use agents.action_apply with the reviewed
token. The app must never assume an old backend applied an ignored choice.

## Acceptance

- Diagnostics can show the detected version, model, observed provider and
  usage evidence without claiming connectivity or current authentication.
- Offer Quick, Normal and Deep reasoning for a single test when supported.
  Explain account usage. Never change defaults or seed scenario history.
- Keep local setup available and keep the context menu unchanged.
- Verify with isolated CLI fixtures and widget checks including cancellation,
  unsupported profiles, unexpected preview responses and absent evidence.
