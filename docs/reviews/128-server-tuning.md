# 128 Verify local tuning on the installed provider

## Round 1 (Antigravity, 2026-12-31, changes since 7e021c82)

1. **High** `packages/maprisma_core/lib/src/llama_probe.dart:152` Stopping a worker during model load or generation could leave its private server using VRAM.
   > Fixed in d85dc152. Handle termination in the worker, kill the private server, close the client and delete the temporary directory. A subprocess test checks both process exit and cleanup.
2. **High** `packages/maprisma_core/lib/src/action_rules.dart:295` Both preview operations accidentally required permission to start a model.
   > Fixed in d85dc152. The new measurement route has a separate rule. The preview tests assert the original checks.
3. **Medium** `packages/maprisma_core/lib/src/provider_measure.dart:92` With several installed Ollama models the largest could cap a smaller model's test.
   > Fixed in d85dc152. Size the trial with only the selected entry. A global draft still goes through normal validation against the full inventory.
4. **Medium** `packages/maprisma_core/lib/src/llama_probe.dart:96` Implicit cache settings and clamped batches could give the wrong identity after editing or applying a preset.
   > Fixed in d85dc152. The probe and the record share normalized settings and match the cache written on apply. Tests cover equivalent settings and a changed V cache.
5. **Minor** `packages/maprisma_core/lib/src/llama_probe.dart:187` A transient HTTP error or a single slow health response could end startup prematurely.
   > Fixed in d85dc152. Retry transient startup failures within the existing deadline.

## Round 2 (Antigravity, 2026-12-31, implementation through 40219537)

CLEAN. Reviewed cancellation, workload limits, stored measurements, provider validation, action rules, protocol, UI state and draft adoption.

## Linux validation

- All 75 focused core tests and eight Python protocol tests passed. Protocol generation checks and core analysis passed.
- A split Qwen4 35B preset reached a verified 106,496-token recommendation through tuning, diagnostics and configuration. The 98,304-token user preset stayed byte-identical.
- Ollama confirmed two allocated contexts for Qwen2.5 0.5B. Strata native quick tuning confirmed its existing default after five trials without saving a preset. Jan, KoboldCpp, vLLM and LM Studio returned output and usage for both prompt sizes. The small-model comparisons measure API throughput including prefill.
- The final three live checks ran individually after a storage repair. Temperature refusal and interruption used synthetic sensor readings. A short test cannot establish sustained stability.
- The live inventory test passed for all seven providers. The final preview's compiled core read the earlier measurement and recommended 106,496 with the original 98,304 still configured. All seven translations contain the same 17 additions.
- The full core suite under a two-CPU quota reported 1,053 passes, 10 skips and 42 failures. Rerunning the failures serially with a longer timeout cleared 29. All remaining 13 also failed on 7e021c82 in dictation, feature discovery, map and usage tests.
- The full Python run reported five failures in 1,462 tests. The three agent details failures and the item details comparison also failed on 7e021c82. The provider operations comparison passed on retry along with both other tests in that module.
- Offline type checking, the isolated Linux preview build and its bundle audit passed.
- All 69 differential cases and the compiled transport check passed. The full Flutter suite passed 890 tests with one skip. All 33 provider settings widget tests passed separately. Flutter analysis reported 159 informational deprecations. Both format checks passed.
