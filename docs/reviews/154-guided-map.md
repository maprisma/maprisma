# 154 Guided setup and daily agent controls

## Round 1 (Antigravity, 2027-01-01, ac36f630)

1. **Major** `packages/maprisma_core/lib/src/agent_benchmark.dart:604` The reviewer suspected that a server ignoring the token limit could send more than 8,192 UTF-16 code units to the UI with a truncation flag, causing it to reject the whole comparison.
   > The production code already rejects such a stream in the core. The first diff omitted the unchanged rethrow at line 364. Replay has no document task. The HTTP wrapper turns a failed exchange into a null result, the direct request throws, and the worker reports an unavailable comparison. Only a complete, bounded response ending with a length limit is marked truncated. Added a loopback regression check in 1ea30f78. A reply of 8,192 code units succeeds and 8,193 produces an HTTP exception. All six replay tests passed.

## Renderer (Antigravity, 2027-01-01, d07d284b)

CLEAN. Two read-only checks covered the viewport cache, pan, zoom and resize.

## Follow-up (Antigravity, 2027-01-01, 1ea30f78)

CLEAN. The reviewer verified the deadline wrapper, rethrow, response boundary and length flag against the full methods and loopback tests.

## CachyOS validation

- Core formatting and analysis passed. The full run passed 1,310 tests and skipped nine. Four process or supervisor cases failed during concurrent builds. All four passed on isolated reruns. The stricter replay boundary test also passed.
- All 69 differential tests and the compiled transport check passed. The isolated Linux release preview built and passed the bundle check.
- Flutter formatting passed. Flutter analysis returned 168 Material API deprecations, including 166 in the previous baseline and two in the new context view and its test. The complete Flutter test run passed 1,042 with one skip. Focused runs also covered the new viewport cache and sign-in cancellation on a narrow map.
- The first Python run ended without a summary. Five non-overlapping groups passed all 1,465 tests in discovery. Type checking passed. All eight HTML manuals and Help PDFs cover the new workflows. The translation checker still identifies the same eight earlier sections in each translated manual. Both edited sections are current.
- The 39-card Xvfb fixture used six software raster threads, mixed updates, hover and 2× scale. In the second ten-second samples the old and new rates were 3.60 and 7.91 fps at 90% zoom, 3.59 and 8.41 at 100%, and 3.02 and 3.50 at 125%. At 125% the visible area still exceeded the texture budget. These are software-renderer samples under varying load.
- The one-minute 1080p tour uses Flutter widget captures with simulated data. The Linux tests used fixtures and a loopback server. Actual GPU energy, local model answers and account mutations were outside those checks. Windows and the independent Omarchy plugin still need verification on their respective systems.

## Windows follow-up (Antigravity, 2027-01-01, a688533f and the packaging fix)

CLEAN. Four read-only diff checks covered guided discovery, Live agents, context review, Windows exclusions for companions and replay, map caching and the Windows manual installation rules.

The initial Windows debug bundle contained no manuals. The Windows build now installs the English PDF and all seven translations beside the Flutter assets. Debug and release copies matched the source files byte for byte. The compiled service found each language in isolation, fell back to English and reported no manual for an empty directory. The German manual opened in the desktop viewer.
