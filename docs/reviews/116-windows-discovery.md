# 116 • Windows discovery and installation

## Scope

Compared the readiness branch with main and isolated this task against 57e89137. No routes, GUI strings, native exports or release jobs changed. The temporary Windows test workflow stays on the verification branch.

## Round 1 • Antigravity

- `lib/src/mcp_plans.dart:296–299,331,383–391` — A missing Windows bridge could abort discovery. Linux also treated a damaged cache as an empty one during updates. Catch bridge lookup errors on Windows and require a complete, readable library before merging on either platform. The regression checks that live variants remain visible while the original bytes stay intact.
- `lib/src/install_presence.dart:40–49` and `test/install_presence_test.dart:27–39,67–88` — A process-lifetime lock prevented Windows fixture cleanup. Allow the caller to own the handle list and close test handles before removing the fixture. The app keeps its handles until exit.
- `test/install_presence_test.dart:229–252` — A directory junction at the record path could pass without testing file replacement. Use a hard link on Windows and verify both the new launch record and unchanged original. The parent junction check remains separate.

The [first Windows run](https://github.com/maprisma/maprisma/actions/runs/52760248973) passed 26 cases. Two lock tests failed during cleanup and PowerShell failed during the ACL assertion. The revised test compares the original, deliberately broadened and repaired ACLs with icacls.

## Round 2 • Antigravity

CLEAN. The Windows configuration bridge pins the parent chain and checks ownership before reading. The library uses the existing private atomic writer. Windows refreshes the launch record even when contents match to restore its protected ACL. Linux retains the existing no-change timestamp behavior. The shared byte-range lock applies to bundles containing a lock file. The Windows tray mutex remains unchanged.

## Round 3 • Antigravity

CLEAN. The Python comparison caught an invalid library key blocking updates to valid siblings. Preserve the reference behavior of ignoring invalid names. An unreadable definition under a valid name still blocks automatic rewriting.

## Windows validation

The [complete core run](https://github.com/maprisma/maprisma/actions/runs/52760708100) recorded 940 passes, 20 skips and 74 failures. Compared with [the previous run](https://github.com/maprisma/maprisma/actions/runs/52757480777), the failing list lost six names in each of the three target suites and the outstanding Git fixture from task 115. No new failing names appeared. Three tests that perform Linux service migration now run only on Linux. Windows explicitly checks both migration entry points and planning leave an owned service file untouched. Both systems exercise configuration previews and damaged libraries.

After the invalid-name correction, the [focused run](https://github.com/maprisma/maprisma/actions/runs/52761497333) passed all 30 Windows tests. The full run predates that correction. Neither run exercises an actual installer transaction or interactive desktop login.

## Linux validation

The combined check stopped on a timing-sensitive project scheduler ownership test. A concurrent retry used a stale library implementation with the new damaged-file test. Two subsequent complete runs with two concurrent suites passed 1,058 core tests with six skips, including a run after the parity fix. All 32 focused tests passed. Core analysis, formatting and type checks passed. Flutter passed 874 tests with one skip and reported 157 informational deprecations. Python passed 1,462 tests with resource warnings.

The first 49 differential cases passed before the read-scan fixture. Rerunning all 20 read-scan cases after the correction completed coverage of all 69 cases. The final compiled release transport check passed.
