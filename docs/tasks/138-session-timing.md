# 138 · Remember scenario results and compare fresh and continuing sessions

## Goal

Use completed tests and the user's own hints in Diagnostics and Tuning.
Separate agent startup from later turns in a single disposable session.

## Protocol and UI

Extend models.benchmark with a Pi-only session goal. Add models.scenarios
to read recent evidence and models.scenario_note for explicit local notes.
Offer both from the shared setup panel. Preserve the simplified menus.

## Acceptance

- Prove three turns in one tool-free isolated process, validate history and
  answers, limit output and duration, and guard cancellation and temperature.
- Keep only bounded numeric evidence, verdicts and explicit user notes.
  Match agent, provider, model, profile and hardware before reusing evidence.
  Keep older measurements visible as historical. Never auto-apply a setting.
- Verify fresh and repeated calls, mismatched configurations, notes, restart,
  cancellation and cleanup in disposable test profiles.

- Offer confirmed deletion of one run, one goal or all goals on the chosen
  connection via models.scenario_delete. Preserve notes and newer unseen runs.
