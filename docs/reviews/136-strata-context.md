# Compare Strata serving contexts

## Round 1 (Antigravity, 2026-12-31, commit 869bc260)

1. **Minor** `packages/maprisma_core/lib/src/private_probe.dart:99–119` A guard can terminate the child during a partial JSON line, an input write or a timeout. The resulting exception can obscure the reason for the stop. A malformed reply can also look like unsupported settings.
   > Fixed in 2a5fee9d. The worker preserves a recorded guard reason on format, I/O and timeout errors. Other broken replies report a failed probe. Added process tests for malformed output and interrupted JSON with thermal, capacity and missing-sensor stops.

## Round 2 (Antigravity, 2026-12-31, commit 2a5fee9d)

**CLEAN**. Confirmed the fix for interrupted replies, malformed output, guard reasons and child cleanup.

## Packaged test finding and round 3 (Antigravity, 2026-12-31, commit 0cb4b430)

1. **Major** `packages/maprisma_core/lib/src/strata_workload.dart:76` The first packaged comparison stopped without results when the second server loaded at 32,768. A separate monitored run verified the 32,768-token window and three answers. It returned zero for `kv_resident` before and after generation. Strata's own dashboard interprets zero as the whole cache in VRAM. A 65,536 window returned 32,768 for the same cache setting.
   > Fixed in 0cb4b430. Accept zero only when the requested resident count equals the loaded window. Reject missing values or zero on larger windows, before and after generation. Analysis and 19 related tests passed. The separate 32K run peaked at 81 °C at the GPU hotspot.

**CLEAN**. Confirmed the fully resident exception and test coverage at both checks.

## Linux checks

The full suites ran on 2a5fee9d before the final resident-cache correction. The targeted checks and rebuilt preview cover 0cb4b430.

- Protocol verification and eight protocol tests passed. The focused runs passed 121 Dart tests and 63 Flutter provider widget tests. The guard fix passed analysis and 24 targeted tests, including the four new process tests. Five language and manual checks passed. The interface and HTML manuals cover eight languages. Eight unrelated manual sections remain flagged for translation updates. The packaged PDFs still need a refresh.
- Strata 0.2.38 and HIP engine 0.1.84 loaded the two local Qwen3.8 Flash Next Coder IQ1_M shards in isolated offline runs. A short 32K smoke test returned the expected answer. A 64K test verified the tokenizer, reported context and cache and three-position retrieval. Total GPU memory use peaked at 22.49 GiB and the hotspot at 78 °C in this trial.
- The Maprisma worker compared the saved 131,072 window and 65,536 on 1,079 shared input tokens. Both recovered three of three codes. The short warm medians were 56.4 and 65.5 tokens/s. The GPU hotspot peaked at 70 °C. Both columns showed partial coverage in the Flutter captures. An edited disposable configuration was refused before loading. The comparison used one slot, text only and a 3,072 MiB VRAM reserve in both servers.
- Core formatting and analysis, Flutter formatting, offline type checking and the Dart AOT transport check passed. All 69 differential tests passed, including one agent activity fixture run in a private PID namespace to avoid a collision with a live process ID.
- Flutter passed 950 tests with one skip. Analysis reported 162 nonfatal deprecations. The development preview passed the Linux bundle audit.
- Python ran 1,462 tests with four failures in agent details and item detail parity. All four failed again and matched task 135 by name.
- The CPU-limited core suite stopped the full offline check with 1,147 passes, 10 skips and 53 failures. The serial retry passed 40. The remaining 13 failures in dictation, feature discovery, map and usage checks matched task 135 by name.
- The packaged worker compared Ollama 4,096 and 8,192 on the small Qwen3.5 0.8B model following the shared launcher changes. Both retrieved all three codes from 2,343 input tokens. A separate cancellation six seconds into Strata startup stopped the task with no result. Neither test contacted an outside listener on port 11434, changed settings or left provider or worker processes behind.
- In the rebuilt preview the saved 131,072 window and 32,768 both recovered 3/3 from 1,079 shared input tokens. Their median speeds were 66.8 and 68.6 tokens/s. The CPU peaked at 71.4 °C and GPU hotspot at 74 °C. The disposable configuration remained byte-identical. No worker remained and the outside listener was untouched. The difference between the two saved-window runs was larger than either within-pair speed difference. No full-window or tuning conclusion follows from this sample.
