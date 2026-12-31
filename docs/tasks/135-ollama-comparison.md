# 135 · Ollama draft testing and comparisons

## Goal

Test an Ollama draft and compare its observed retrieval and speed with saved
settings without writing the live model store or restarting the user's server.

## Contract and UI

Extend models.validate_draft and the existing Linux tuning card to writable
Ollama configurations. Each run needs one local model, one request at a time,
an explicit context and a private GPU server. Keep approval separate.

## Acceptance

- Give each run its own isolated network, process tree, model view and home.
  Never fall back to the user's service. Refuse missing isolation or GPU use.
- Launch with bounded, validated settings. Verify the loaded model digest and
  context. Report only measured input and partial coverage. Compare identical
  prompts, three exact retrievals and three warm generations.
- Preserve temperature and capacity checks, cancellation and stale detection.
  Discard incomplete comparisons. Test against a shared read-only model.
- Check Strata's available measurement controls separately.
