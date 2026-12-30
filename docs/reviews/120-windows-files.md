# 120 • Windows add-ons, writes and activity

Inspected the readiness changes against main and isolated this task against 5a51fdba. No protocol or GUI changes. The workflow for verifying the Windows core remains on the test branch.

## Round 1 • Antigravity

- `test/write_path_test.dart:307–317` — A junction at the staging filename could be rejected simply because its target was a directory. The test now opens a real partial file directly, confirms it can be read through the junction and verifies that download staging refuses the aliased route. A separate hard link checks the single-name rule.
- `test/write_path_test.dart:391–405` — Windows could still hold the executable open immediately after stopping the surviving terminal job. Teardown now waits for the fixture processes belonging to this test before removing the temporary folder.

## Coverage

- Add-on file preview previously instantiated Linux file operations on Windows. Preview and the installation worker now use one factory with the same platform adapter as the verifier. The archive tests retain their memory and expansion bounds.
- Apply and undo use current-account configuration fixtures. Download staging handles are queried and closed by the adapter that opened them. Windows terminal tests start two separate jobs and check descendants with both live and exited leaders.
- A compiled Windows fixture launches the real activity MCP server over inherited stdio. The tests check process creation times, concurrent reports, stale handles and UTF-8 CLI exports. Windows reports now use private atomic writes. The export test allows two minutes for multiple source launches without changing application deadlines.

## Round 2 • Antigravity

CLEAN after strengthening the junction and teardown checks.

## Validation

- The [focused Windows run](https://github.com/maprisma/maprisma/actions/runs/52785089024) passed all 21 cases before the final test refinements and private report writer. Linux passed all 21 focused cases again after those changes.
- Linux passed 1,059 core tests with six skips, 874 Flutter tests with one skip, 1,462 Python tests with resource warnings, all 69 differential cases and the compiled transport check. Formatting, core analysis and type checks passed. The combined command stopped at 157 existing Flutter informational deprecations. Flutter analysis passed with nonfatal infos and the widget suite ran independently.
- [Full Windows core run](https://github.com/maprisma/maprisma/actions/runs/52785526783) recorded 990 passes, 20 skips and 29 failures. Compared with [task 119](https://github.com/maprisma/maprisma/actions/runs/52783193691), the nine targeted failures cleared, three per suite. No new failing test names appeared.
