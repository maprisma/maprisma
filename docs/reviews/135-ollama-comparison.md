# Ollama tuning comparisons

## Round 1 (Antigravity, 2026-12-31, commit 71d04502)

**CLEAN**. The read-only review covered the change from 8b0e820b through 71d04502. It checked the isolated service, manifest and model identity, stale detection, temperature and memory checks, matched inputs, protocol, UI scope, measured coverage and localization.

## Linux checks

- Protocol verification and eight protocol tests passed. Focused runs passed 80 core, 58 Flutter provider widget and five language and manual checks. Eight languages have updated UI and HTML manuals. Eight unrelated manual sections remain flagged for translation updates. The packaged PDFs still need a refresh.
- Disposable Ollama servers using Qwen3.5 0.8B Q8 on the GPU retrieved all three codes at 4,096 and 8,192 with 2,343 input tokens. A longer run initially exceeded the HTTP response limit because Ollama included a token array. After bounding generation responses at 1 MiB and discarding the array, the 32,768 and 65,536 windows each retrieved three of three from 20,411 input tokens. Both showed partial coverage in the light and dark captures. The short warm medians were 434.0 and 413.5 tokens/s. The GPU hotspot peaked at 59 °C.
- Each run checked the loaded context, model digest and positive GPU memory before and after generation. The global cache and flash settings were requested at startup. The API does not verify their effective values or the specific GPU. Cancelling halfway discarded the incomplete pair. Editing a disposable preset between servers prevented the second run. The fixture matched its original bytes after cleanup.
- Strata 0.2.38 rejected the same small GGUF in a read-only custom launch plan. The installed Coder IQ1_M model accepted 32K and 64K launch plans. Its native quick tuning plan suggested increasing resident cache to 64K. No Strata inference was run.
- Core formatting and analysis, Flutter formatting, offline type checking and the Dart AOT transport check passed. Flutter analysis reported 162 nonfatal deprecations.
- Flutter passed 945 tests with one skip. Python ran 1,462 tests with four failures in agent details and item detail parity. All four failed on retry and matched the previous task by name.
- All 69 differential cases passed across runs. The first 33 ran with an isolated process list and a read-only system. The legacy migration fixture needed a normal writable test environment. The remaining 35 cases passed there and the process-ID-sensitive agent activity case passed in a private PID namespace.
- The development preview passed its Linux bundle audit. With a listener already occupying the usual Ollama port, the packaged worker tested a 2,048-token draft on 1,079 input tokens, cancelled an active request after model load and compared 4,096 and 8,192 on 2,343 input tokens. All completed rows scored 3/3. None of the three operations contacted that listener, changed the disposable service settings or left provider or worker processes behind.
- The full offline check stopped in the CPU-limited core suite at 1,135 passes, 10 skips and 55 failures. A serial retry passed 42. The remaining 13 failures matched task 134 exactly in dictation, feature discovery, map and usage checks.
