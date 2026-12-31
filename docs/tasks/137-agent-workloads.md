# 137 · Simplify menus and measure document retrieval through an agent

## Goal

Remove Diagnostics and Tuning from context menus. Keep access through Details.
Test the complete path with progressively longer synthetic documents.

## Protocol and UI

Extend models.benchmark for the Large documents goal. Keep the existing
question and file checks, add matched direct and agent document requests
and show the measured input and correctness of each. Keep models.compare
and other goals unchanged.

## Acceptance

- Exercise secondary click and Details for agents and providers.
- Require a known context budget, live temperature readings and stable
  provider, model and agent bindings. Keep the measurement lock and cancellation.
- Limit sample sizes, check three positions, alternate order and stop on
  failed retrieval. Do not retain prompts, accept partial checks as validation
  or automatically apply settings.
- Verify on a local GPU with disposable settings. Test the GUI and worker.
