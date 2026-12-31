# 133 · Validate tuning drafts

## Goal

Exercise proposed llama.cpp settings on Linux before a user approves them.
Measure the actual input size, startup and warm inference in a disposable
server. Preserve the active service, agent settings and existing drafts.

## Contract and UI

Tuning offers Test draft for a writable, single-model llama.cpp draft.
models.validate_draft uses the same key, model and values as config_preview.
It launches the test only on request. Expose progress and cancellation
through the existing task API and models.monitor. Show measured results
and clear them after edits. Keep the existing approval and Undo workflow.

## Acceptance

- Resolve settings and the model from local configuration. Reject unsupported
  or ambiguous settings and unsafe resource demands. Accept no caller paths,
  arbitrary flags or endpoints. No service restarts or settings writes.
- On a private socket use bounded synthetic long input, verify no truncation
  and run repeated warm completions. Distinguish the requested window from
  actual coverage. A partial exercise cannot validate the full window.
- Protect startup and inference with the thermal guard, cancellation and
  cleanup. Retain no prompts or generated text.
- Test failure, cancellation, stale results and a real disposable Linux run.
  Other providers and platforms retain their existing tuning workflows.
