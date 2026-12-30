# 126 Goal-based provider tuning

## Goal
Keep Diagnostics read-only. Offer plain-language choices in Tune for this PC, use model and hardware data to prepare a reviewable draft, and make the same goals available in Ask AI.

## Routes
Add an optional goal to models.tune and support a sustained workload profile for provider configuration. Preserve existing callers.

## UI and acceptance
Use the maximum estimated context for each goal. Only shorten a window explicitly in Advanced. Cover the Linux llama.cpp benchmark, other providers with verified settings or advice, hardware limits, short contexts, draft review and example prompts. Never run a benchmark through Ask AI or change live settings without the existing review flow.

## What the window means

A window includes system instructions, files, conversation and generated text. Every goal asks for the largest estimated window under its placement and cache settings. The trained limit, available memory after the reserve, provider limits and compatible measurements can reduce it. A faster goal can use more GPU layers, which leaves less GPU memory for text. A larger window can cost speed or require a smaller model. An estimate is neither a load test nor a guarantee that the next request will fit.

Diagnostics only reads status and recorded results. The separate tuning view uses the host running Maprisma. Global settings affect all models of that provider. A goal prepares a draft when there is enough model information. For Strata the user follows its launch workflow. Where a provider controls its own batching, multiple goals can have identical settings.

## Evidence and verification

- [llama.cpp server options](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) describe memory fitting and parallel slots. [llama-bench](https://github.com/ggml-org/llama.cpp/blob/master/tools/llama-bench/README.md) reports prompt and generation throughput separately.
- [Ollama context length](https://docs.ollama.com/context-length) explains the memory cost of longer contexts. [LM Studio load](https://lmstudio.ai/docs/cli/local-models/load) documents its memory estimate before loading.
- From `packages/maprisma_core`, run `MAPRISMA_LIVE_PROVIDER_TESTS=1 dart test -r expanded test/local_provider_goals_test.dart` on Linux to collect local facts without starting a service or writing settings. Counts cover each installed provider's scopes and goals. Inspect unknown and blocked counts separately. This check makes no inference requests.
- Run `MAPRISMA_LIVE_INFERENCE_TESTS=1 dart test -r expanded test/local_provider_smoke_test.dart` separately when a local model is already loaded. It sends one short synthetic request to the first installed model confirmed loaded on each eligible local IPv4 server. It checks for a text response and reports the runtime window and rates when available. It skips servers without a matching model. The default suite uses a disposable loopback fixture. Do not mix this opt-in with inventory checks or run a benchmark as part of it.
- In the UI compare a model with a known limit, a model with missing metadata, and a model inheriting an explicit larger default. Check that the Advanced shortcut opens confirmation, a cancelled preview preserves the draft, and diagnostics offers no tuning actions. Try the editable provider examples in Ask AI with a controlled helper.
