# 136 · Compare Strata serving contexts

## Goal

Test the installed Strata model at its saved context and an alternative
window without applying a preset or touching an existing service.

## Protocol and UI

For eligible Linux HIP installations, models.config includes the saved
context and supported test windows on the selected model. Compare contexts
uses models.validate_draft with compare true and the context alone.
Keep native Measure and tune available separately.

## Acceptance

- Allow only verified local serving configurations. Use a disposable home,
  isolated processes and network, read-only model files, a single request
  slot and at least 3,072 MiB of reserved GPU memory in both runs.
- Check temperatures, disk-backed weight sizes, available memory, GPU use,
  model identity and engine context. Refuse stale and incomplete results.
- Score the same three codes in bounded prompts. Report partial input
  coverage and median warm speed. Preserve cancellation and never write a
  preset or interpret a sample as a full-window result.
- Exercise the packaged worker on the installed GPU and verify cleanup.
