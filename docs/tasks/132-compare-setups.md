# 132 · Compare local setups

## Goal

Identify a validated local agent, provider and model for a selected use case.
Give the user an explicit route to review provider changes and undo them.

## Contract and UI

From Diagnostics, models.candidates lists active eligible connections.
The user selects two to six and a goal. Run models.compare only on request,
with models.monitor for the comparison, progress and cancellation.
Rotate the order for three rounds. Each round uses the existing direct,
agent and file tests with a fresh agent profile. Show medians and failures.
Review the winner in Tuning, then reuse the existing preview, Apply and Undo.

## Acceptance

- Validate all identities and permissions. Do not start a provider or load
  models. Reject stale bindings and invalidate a recommendation on changes.
- Require correct replies and file proof on every round. Use verified goal
  evidence, omit unknowns, and report a close result without a winner.
- Serialize tests under the thermal and cancellation guard. Retain no
  generated content. Preserve unsaved edits and require approval for writes.
- Exercise multiple real CLIs, cancellation, failure and tie cases on Linux.
  Other platforms keep the existing diagnostic and tuning actions.
