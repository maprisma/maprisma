# Validate tuning drafts

## Round 1 (Antigravity, 2026-12-31, implementation through b6876b7d)

1. **Minor** `packages/maprisma_core/lib/src/draft_validation.dart:99–101` Discovery accepts a quoted model path, but resolving the raw INI string in the test fails. A missing file also appears as a server failure.
   > Fixed in a6fe2b08. Share the discovery parser, check the resolved file identity and refuse unavailable declarations before launching. Added a regression using a quoted filename with spaces and a missing model.

## Round 2 (Antigravity, 2026-12-31, commit a6fe2b08)

CLEAN. The reviewer confirmed the path fix, temperature peak ownership, UI display and protocol changes since b6876b7d.

## Linux checks

- Protocol verification passed. The final contract check passed all eight tests. The initial focused runs passed 96 Dart tests and 48 provider widget tests. Subsequent runs passed 20 thermal and draft tests, nine draft widgets and 27 context, setup and draft tests. The light and dark widget captures replayed real measurements.
- The private worker exercised Qwen3.5 0.8B Q8 on the discrete Vulkan GPU. An 8,192-token window accepted 7,936 input tokens. A 262,144-token draft exercised 32,768 input tokens and reported partial coverage. Short warm generations followed both long inputs. This checks execution and truncation, not response accuracy or sustained throughput. Cancelling a third job stopped inference and removed the private socket. The tracked preset and Pi settings stayed byte-identical.
- The final Linux preview passed the bundle audit. Its packaged worker refused a two-slot draft and a changed preset. With a quoted model path the worker reached the 7,936-token target, reported three warm rounds, the GPU and measured peak temperatures, and left no socket or setting changes.
- The full offline check stopped at the core tests under a CPU quota with 1,132 passes, 10 skips and 35 failures. A serial retry passed 22. The remaining 13 matched the baseline test names in dictation, feature discovery, map and usage checks.
- Core formatting and analysis, offline type checking and the AOT transport check passed. Flutter analysis reported 162 nonfatal deprecations. Two interrupted processes required fresh runs of the Flutter and differential suites.
- Five localization and manual tests passed. Updated the interface and manual sources in all eight languages. The manual checker still flags eight unrelated earlier sections for translation updates. The packaged PDFs have not been regenerated.
- The Python suite ran 1,462 tests with five failures. The system map parity check passed on retry. The other four matched the prior baseline in agent details and item detail parity.
- All 69 differential cases passed. The full Flutter suite passed 935 tests and skipped one.
