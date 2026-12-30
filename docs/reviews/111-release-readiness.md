# 111 • Release readiness

## Round 1 (Antigravity, 2026-12-30, 87ed71a7, 064be35c and db46d6bb)

CLEAN for the catalog filter, browser ordering, regression tests and version changes.

## Round 2 (Antigravity, 2026-12-30, Windows fixtures before 12dee864)

1. **Medium** `flutter_app/windows/CMakeLists.txt:6` The test-only build returns before the desktop Unicode definitions.
   > Fixed in 12dee864. Both builds now define Unicode on the shared native target.
2. **Medium** `packages/maprisma_core/test/sqlite_numbers_test.dart:19` Invoking Python by name can open the Microsoft Store or fail on a clean Windows machine.
   > Fixed in 12dee864. Seed the database through the packaged SQLite library and copy the committed WAL before closing it. The integrity and no-write assertions remain.

## Round 3 (Antigravity, 2026-12-30, 12dee864)

CLEAN for the revised build and database fixtures.

## Round 4 (Antigravity, 2026-12-30, 87ed71a7)

CLEAN for Windows file identity and the reused folder regression test.

## Live checks

- The isolated Linux UI opened Ask AI with an editable model selection request. No helper request was sent. The download service fetched a public SmolLM2 135M Q4_K_M file into a temporary directory. Its checksum matched the upstream object and llama.cpp answered a test question.
- The live Qwen catalog originally listed a calibration file and MTP helper. The revised service returned 26 choices with a single Q4_K_M recommendation and neither auxiliary file.
- A Vulkan llama.cpp benchmark of TranslateGemma 4B Q4_K_M returned 6,244 prompt tokens/s and 195 generated tokens/s on this PC. Reviewed the plan without applying it. Verified detection of a stopped Strata installation in an isolated profile. No service restart.

## Validation

- Linux preview build and bundle audit passed. Core analysis, formatting, type checks, helper export, 69 differential cases and the compiled transport check passed. Flutter passed 874 tests with one skip. Flutter analysis reported 157 informational deprecations, with no warnings or errors.
- The combined check stopped after 1,048 core passes, six skips and three Project Center process failures under parallel load. All three passed on serial retry. Ran the remaining gates separately. The later file identity change also passed all 19 map chain tests and core analysis.
- Clean Windows runner [baseline](https://github.com/maprisma/maprisma/actions/runs/52742547174) had 280 failures without the native dependencies. [With both DLLs](https://github.com/maprisma/maprisma/actions/runs/52743433218) it had 234. A [full run with portable fixtures](https://github.com/maprisma/maprisma/actions/runs/52744043286) had 789 passes, 20 skips and 221 failures. These counts include Linux-specific assumptions. History ownership and several service and path fixtures still need investigation.
- The [final focused Windows run](https://github.com/maprisma/maprisma/actions/runs/52744510107) passed 17 tests with one Linux-only skip, including reused model file identity. The full Windows count predates the last fixes. Windows desktop verification and signed 2.5.0 add-ons remain pending.
- The 1,462-test Python run flagged stale version footers in eight PDFs. Rebuilt all eight from the existing localized sources, retaining the previous manual's plugin version 2.6.5. All three packaging tests and the refreshed preview bundle audit passed on retry. The manual generator flagged pre-existing translation drift in nine sections, with valid markup.
