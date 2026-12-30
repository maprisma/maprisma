# 115 • Windows project and foundation checks

## Round 1 • Antigravity

CLEAN. The [Windows diagnostic run](https://github.com/maprisma/maprisma/actions/runs/52755199921) reproduced 25 failures. It identified the system-scoped Git for Windows converter as the rejected setting. The exception requires its exact key, value, platform and scope. Project Git disables conversion on diff, log, grep and diff-tree. The local override regression exercises the refusal path.

## Round 2 • Antigravity

CLEAN after extending Windows directory pinning to cover creation of the settings lock. The regression uses the settings API with a real directory junction and verifies that the target stays empty.

## Coverage

Linux retains six platform-specific cases for write protection with Unix ownership and mode bits, pinned descriptor semantics, pidfd and gsettings. Windows exercises the native ACL, reparse-point refusal, rejected writes through file links and refusal of additional agent access in a broadly writable project. A simulated write failure now works even with elevated privileges.

## Round 3 • Antigravity

CLEAN. The [first patched Windows run](https://github.com/maprisma/maprisma/actions/runs/52755564522) passed 230 cases and failed nine. The project fixture now uses the Windows account's temporary folder instead of the shared runner checkout. The long branch still exceeds 240 characters, split over two components with long paths enabled in the disposable repository. The ACL assertion distinguishes a missing user rule from unexpected grants.

## Round 4 • Antigravity

- `flutter_app/windows/runner/history_file.cpp:326` could leave the Administrators group as the default owner of a newly created store and deny access in the user's next ordinary session. The private directory operation now sets the account SID as owner. The Windows test verifies ownership alongside allowed trustees.
- `flutter_app/windows/runner/history_file.cpp:342` changed the folder permissions without propagating inherited rules to existing children. The operation now uses SetSecurityInfo with a protected DACL, by handle while the directory chain is pinned. Existing explicit child permissions remain separate.

## Round 5 • Antigravity

CLEAN. The Windows fixture resolves the account's short temporary path to its canonical directory before comparing it with worker paths. A strict removal request for a non-repository now fails before consulting Git's system LFS settings.

## Round 6 • Antigravity

CLEAN. The [Windows focused run](https://github.com/maprisma/maprisma/actions/runs/52757412534) passed 238 of 239 tests. The remaining fixture embedded raw Windows paths in Git config, turning backslashes into escape sequences. Paths written to the fixture config and marker commands now use forward slashes.

## Linux validation

- All 244 focused tests passed. The combined check stopped on two parallel timing failures in process groups and project scheduling. Both passed serially. Two complete runs with two concurrent suites passed 1,057 core tests with six skips. All nine Git tests passed again after the last Windows fixture change.
- Core analysis, formatting and type checking passed. Flutter passed 874 tests with one skip and reported 157 informational deprecations. Python passed 1,462 tests with resource warnings. All 69 differential cases and the compiled release transport check passed.

## Rounds 7 and 8 • Antigravity

CLEAN for the LFS cleanup. The [path-corrected Windows test](https://github.com/maprisma/maprisma/actions/runs/52757745115) reached the locked worktree case with an ignored attributes file still present. Cleanup now removes the nested attributes and restores both tracked blobs immediately after the LFS refusal check. Linux caught the duplicate deletion in its symlink-only block. Removed it and reran all nine Git tests. Final review CLEAN.

## Windows validation

The [complete core run](https://github.com/maprisma/maprisma/actions/runs/52757480777) recorded 922 passes, 20 skips and 93 failures, down from 118. No newly failing names appeared. Application code matches the candidate. The run preceded the Git fixture path and cleanup corrections. Six Linux-only cases are excluded on Windows and two new Windows-applicable regressions cover directory junctions and local converter overrides.

The [final focused Windows run](https://github.com/maprisma/maprisma/actions/runs/52758374693) passed all 239 cases in Foundation, AI Project Center and Project Git. The sole subsequent edit removed a duplicate deletion from the non-Windows test branch. The full suite was not rerun after those fixture edits.
