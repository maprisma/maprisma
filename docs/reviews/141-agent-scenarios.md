# 141 · User-controlled tuning and agent scenarios

## Round 1 (Antigravity, 2026-12-31, commit 9d2bd9ea)

1. **Major** `packages/maprisma_core/lib/src/comparison_evidence.dart:211` OpenCode profiles without an explicit context could offer the document scenario and then skip every sample, even with known provider and training limits.
   > Fixed in c8d3ce66. The evidence calculation uses the same window as the temporary OpenCode profile, bounded by the live per-request and training limits. Tests cover both providers, an explicit smaller limit and missing information.

## Round 2 (Antigravity, 2026-12-31, commit c8d3ce66)

**CLEAN**. Confirmed the fix and its regression checks.

## Verification

- The final 88 focused core checks passed with installed Pi, Oh My Pi, OpenCode and DeepSeek Harness clients against synthetic responses. The 96 focused setup and comparison UI checks passed. Core analysis, protocol checks and localization tests passed.
- A private Linux preview showed all three new benchmark menus. Follow-ups appeared only on Oh My Pi among these three. The missing preference stayed off after startup. Opening the menus generated only inventory requests. No user scenario, provider tuning or settings application occurred.
- An older DeepSeek Harness installation lacked the read-only permission controls. The app checks these controls before offering a benchmark. Linux bundle verification passed after recompiling the core for the OpenCode correction.
- The full Flutter suite passed 962 tests with one skip. The core suite reported 1,192 passes, ten skips and 43 failures. Focused retries left 13 failures matching the previous baseline in dictation, plugins, map status and usage checks. The four failures among 1,462 Python checks matched the previous run. These remain open.
- All 69 differential cases, offline type checks and the release transport check passed. The HTML editions were updated. Packaged PDFs have not been regenerated.
