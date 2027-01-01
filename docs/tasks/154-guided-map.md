# 154 Guided setup and daily agent controls

Branch `task/154-guided-map`. The starting revision is `69b85801`.

## Goal

Help a newcomer choose a setup, try a connection and find a tool in everyday language. Let returning users jump to a session, inspect a subscription or review context usage. Compare answers to one reviewed task on local models.

## Routes

Extend desktop.clients with companion IDs and desktop.launch_client with fixed Linux companion targets. Add an optional replay to models.compare. Keep the existing rules, worker isolation and review flows. No credentials, automatic account switching or project execution in replay.

## UI

Quick start in Discover, live agent panel on the AI Map, context review, local comparison and optional launchers for Playground, AI Journal and LLM Monitor. Translate the interface and manual into all supported languages. Produce a one-minute tour using offline examples.

## Acceptance

- Exercise guided discovery and the sample map with no download, installation or configuration write.
- Exercise narrow layouts, focus, switching to a running terminal, account actions and offline analysis of cached tools and skill metadata. Explicitly label estimates and incomplete coverage.
- Only launch known desktop programs on request. Test unavailable and replaced programs.
- Replay a bounded task on distinct, current local model connections. Redact recordings and reject stale identities. Keep normal benchmarks separate.
- Run the core, reference and Flutter suites, build and inspect the Linux preview, then hand the tested commit to Windows. Native Omarchy work follows Windows verification.
