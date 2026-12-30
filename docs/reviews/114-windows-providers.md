# 114 • Windows providers, plugins and usage

## Round 1 • Antigravity

- `test/support/research_helper.dart:8` waited for EOF before answering a framed worker request. It now reads two lines followed by exactly the declared number of bytes, rejecting truncation.
- `test/support/research_helper.dart:30` used the two-call fixture for single-call research refusal. It now uses the single prompt file and repeats the decision when no proposal was supplied. The test still counts calls.

## Round 2 • Antigravity

- `lib/src/usage_rpc.dart:52` could leave descendants alive when a Windows usage query ended. The native bridge now launches the executable suspended, assigns it to a kill-on-close job and resumes it with separate input and output pipes. The timeout fixture starts a child and verifies that both executable files can be deleted.
- `test/usage_refresh_test.dart:391` used a colon between Windows PATH entries. The test now uses the host separator and normalizes compared file paths.
- `test/provider_config_routes_test.dart:225` exercises invalid UID rejection on Windows. A second Windows account is outside the fixture. The real listener and connected socket exercise the native SID checks for the current account. The supported targets for these checks are Windows and Linux.

## Round 3 • Antigravity

- `test/feature_plugins_test.dart:1274` used chmod on Windows. The fixture now runs both chmod calls and creates the setsid link only where the Unix commands are used.
- `test/usage_refresh_test.dart:79` assumed a specific spelling for SystemRoot. The setup now uses the shared environment helper which compares keys case-insensitively. The remaining Unix permission calls are confined to the Unix fixtures.

## Round 4 • Antigravity

CLEAN.

## Linux validation

- All 126 focused tests passed. The first combined check stopped at four parallel Project Center failures. The four passed serially and the complete core suite passed with two concurrent suites, 1,056 passes and six skips.
- Core analysis and formatting passed. Flutter passed 874 tests with one skip. Its analyzer reported 157 informational deprecations. Python passed 1,462 tests with resource warnings. Type checking, 69 differential cases and AOT release transport validation passed.

## Windows validation

The [native process and provider run](https://github.com/maprisma/maprisma/actions/runs/52753901167) passed all 126 tests. It includes a real loopback server and a synthetic child process. The Windows update tests verify refusal of unsupported executable snapshots. No real model, subscription, scheduled task or signed production update was used.

The [final focused Windows build](https://github.com/maprisma/maprisma/actions/runs/52754340797) passed all 126 tests again with the portability cleanup. Its application and test files match the candidate.

The [Windows core run](https://github.com/maprisma/maprisma/actions/runs/52753956778) recorded 901 passes, 20 skips and 118 failures. It used the same application code and preceded the last two test-only portability edits. Compared with [the previous baseline](https://github.com/maprisma/maprisma/actions/runs/52750885045), 29 failures cleared and no new failing names appeared. These include all 28 targeted cases and the Strata malformed JSON loaded-model test. Foundation and AI Project Center now lead with nine failures each.
