# 139 · Measure follow-up replies in Hermes and OpenClaw

## Goal

Measure the first reply and two follow-ups through one isolated agent session.
Include process startup in the first measurement. Preserve Pi's RPC path.

## Protocol and UI

Extend the existing Linux models.benchmark session goal to Hermes and OpenClaw
via ACP. Keep the existing turns result and private scenario history. Offer the
goal in single-setup benchmarks and history in Diagnostics and Tuning.

## Acceptance

- Give the benchmark a disposable profile and isolated network. OpenClaw's
  temporary gateway must be reachable only within that network.
- Match ACP replies to their request and session. Verify ordered prior turns at
  the provider, strip tools and reject unexpected actions or incomplete exchanges.
- Keep temperature, cancellation, configuration and accuracy checks. Never
  change an agent profile or fill a tuning draft from this test.
- Exercise installed CLIs against a loopback responder and real local models.
