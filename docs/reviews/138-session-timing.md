# Scenario history and Pi follow-up timing

## Round 1 (Antigravity, 2026-12-31, commit a7a3d2bc)

1. **Major** `packages/maprisma_core/lib/src/protocol_recording.dart:74–81` When a user closes the history dialog just after a completed task, tasks.cancel returns the same result as tasks.status. An optional protocol recording can then include the user's note.
   > Fixed in 5d657d6b. Redact notes in task cancellation responses as well as status, lookup and note requests. Exercised all four routes with nested note text.
2. **Major** `packages/maprisma_core/lib/src/pi_session.dart:183–186,207–213` An unexpected child exit can leave a broken-pipe error unobserved between prompts.
   > Fixed in 5d657d6b. Watch the input sink before writing, await a bounded flush and close during cleanup. Added a process test with an early CLI exit. The real Pi session and loopback tests also passed.

## Round 2 (Antigravity, 2026-12-31, commit 5d657d6b)

**CLEAN**. Confirmed cancellation redaction, awaited and guarded input handling and the new regression checks.

## Coverage finding and round 3 (Antigravity, 2026-12-31, commit 56ca1e4b)

The full suite flagged a missing entry for models.scenario_note at `packages/maprisma_core/test/action_rules_test.dart:280`. This operation writes only local application state. Added the route to the application-state group in `action_rules.dart`. The classification table is used by the coverage test. The handler and runtime permission checks are unchanged.

**CLEAN**. Confirmed the classification. Static analysis and all 20 action rules and scenario history tests passed after this correction.

## Round 4 (Antigravity, 2026-12-31, commit d22056c0)

**CLEAN**. Reviewed the added protocol, local storage, confirmation dialogs, localization, manuals and regression tests for removing single results and resetting one or all goals on the selected setup. A reset targets only the identifiers loaded for the confirmed scope. An invalid, stale or foreign identifier prevents the entire write. Newer scores and independent notes survive.

## Linux checks

- The initial 69 focused Dart tests passed, including the installed Pi CLI against a synthetic loopback responder. The review fixes passed analysis and all 70 focused tests. Broader suites began before those fixes. The targeted checks and rebuilt preview cover 5d657d6b.
- Flutter passed 92 setup, comparison and provider configuration checks. All 13 setup widgets passed again with the follow-up suggestion. A separate capture replayed the two measured sessions with an example note. Five localization and manual checks passed. The UI and HTML manuals cover eight languages. Eight unrelated manual sections remain flagged for translation updates. The packaged PDFs still need a refresh.
- The development core used the installed Pi executable in a private tool-free sandbox with Qwen3.5 0.8B on llama.cpp. Both trials returned the correct codes with 387, 414 and 441 input tokens. First requests took 322 and 296 ms. The two following requests took 194 and 67 ms, then 70 and 67 ms. Reopening the core recovered the scores and user note. Editing and clearing a test note preserved the scores. No user prompt or conversation content was used.
- Protocol verification and all eight protocol tests passed. Offline type checking passed.
- The packaged worker ran two additional Pi sessions. Each took 295 ms for the first reply. Follow-ups took 68 and 67 ms, then 67 and 67 ms. All twelve replies across four sessions were correct. The provider restart marked old scores historical. Cancelling during a session left no saved run. The separate Pi document, Hermes file and OpenClaw basic checks still had accuracy failures on the small model. No preset was applied.
- The final reset changes passed 22 Dart and 94 Flutter tests, the protocol checks and five localization and manual checks. Dart analysis was clean. Flutter reported 162 informational deprecation notices. The rebuilt Linux preview passed its bundle audit. In a disconnected disposable home its packaged worker deleted one run, rejected stale and mixed selections, reset one goal, reset all goals for one setup and preserved notes and the other setup across restarts.
- Full suites ran before the reset changes. Flutter passed 955 with one skip. Dart had 56 failures under a CPU quota. Serial retries left 14, including the route classification fixed in 56ca1e4b. The other 13 match the prior baseline by name. Python ran 1,462 tests with four failures matching the previous baseline. The 68 differential cases and separately isolated PID case passed, as did the release transport check. Windows and CachyOS verification remain pending.
