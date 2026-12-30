# 128 Verify local tuning on the installed provider

Author Codex · Branch `task/128-server-tuning`

## Goal

Use actual local inference to check model capacity. Preserve working presets and distinguish measured results from estimates. A model's advertised maximum alone cannot predict memory use.

## Routes

`models.tune` keeps its existing preview and Undo flow. On Linux an advanced llama.cpp preset uses an isolated server. The worker tests up to three windows from the current setting, within the GGUF training limit, with at least 512 MiB remaining on the monitored GPU. It verifies the slot, prefills up to 131,072 tokens, and measures a separate short generation. A different build, GPU identity, companion file or relevant preset invalidates the stored result.

`models.measure` is a user-initiated worker for one installed local model. It accepts a provider key, exact inventory name and single-session profile. Ollama tests per-request contexts, including GPU placement. Strata runs native quick tuning with preset saving disabled. Its own benchmark history is retained. Other loaded engines compare two input lengths using local API timings. No arbitrary URL, flags or commands. Neither diagnostics nor Ask AI starts these tests.

## UI

Tune for this PC offers a model selector for global settings. Show the observed context, GPU fraction and generation rate where available. Only the user's explicit action copies an Ollama result into the global draft. The usual review, validation and context reduction checks still apply.

## Acceptance

- Cover split files, CPU tensors, speculative decoding, training limits, failed probes, peak memory and incompatible cache settings.
- Verify a live measurement survives the worker, record, diagnostics and settings round trip. Compare the saved preset before and after preview.
- Refuse a busy Ollama server, remote models and invalid model IDs. Test measured draft selection and Strata outcomes. Confirm other engines do not load a different model.
- Check command cancellation, translation parity, the protocol, Linux build and the Windows handoff.

## Workload limits

Each Linux core runs one tuning or measurement worker at a time. Check available CPU and GPU hwmon readings before launch and once per second while running. Stop the worker at 85 °C on the CPU or 95 °C on the GPU, or 10 °C below a lower reported critical limit. Unsupported sensors do not block tuning. This cannot protect against power loss or enforce limits on external services.
