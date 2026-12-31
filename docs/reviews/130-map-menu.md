# First-level setup commands

## Round 1 (Antigravity, 2026-12-31, working tree against 5db368f8)

1. **Minor** `flutter_app/lib/map_addons_focus.dart:194` An add-on providing a connected agent and an unrelated disconnected agent hid both actions because both rows counted as candidates.
   > Fixed in e8850a0c. Count only eligible targets. The tests cover the single eligible target and the ambiguous two-target case.

## Round 2 (Antigravity, 2026-12-31, implementation e8850a0c)

CLEAN. The follow-up verified candidate filtering and both regression tests.

## Linux checks

- 94 focused Flutter tests passed. The full Flutter run started before the add-on fix and recorded 899 passes, one skip and one failure in the mixed add-on test. All 15 tests in that file passed when run again against e8850a0c.
- The eight manual entries match the localized labels. Protocol verification, formatting, analysis with nonfatal deprecation notices, the Linux preview build and its bundle audit passed.
- The repository check stopped at the core tests, with 1,071 passes, 10 skips and 48 failures under a CPU quota. 35 passed on serial retry. The other 13 match the previously verified baseline in dictation, feature discovery, map and usage checks.
- Offline type checking passed. The Python suite ran 1,462 tests with four failures matching the earlier agent detail and item detail baseline.
