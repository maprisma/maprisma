# 134 · Compare current and proposed settings

## Goal

Check whether a local model can retrieve three exact values across a long
input. Compare the current saved settings and a draft on identical input.
Preserve the single draft test and the separate approval and Undo workflow.

## Contract and UI

Tuning offers Compare with current alongside Test draft. The optional
compare flag on models.validate_draft runs two serial private servers on
Linux. The results show configured and tested sizes, exact retrieval at
three positions, startup, warm performance and overall temperature peaks.
Keep the measurement lock, monitor and cancellation for the entire job.

## Acceptance

- Use the same GGUF, device, randomly generated markers and input across
  both runs. Bound input by the smaller window minus 256 and 32,768 tokens.
- Verify prompt and output counts. Report incorrect retrieval separately
  from truncation, incomplete runs and unavailable settings. Keep prompts,
  sampled codes and model answers out of the result, history and logs.
- Reject stale inputs, invalid overrides and unsafe resource conditions.
  Never apply changes or select a winner automatically. Edits clear results.
- Test cancellation, wrong answers, partial coverage and a live GPU run.
  Assess Ollama isolation separately before exposing provider controls.
