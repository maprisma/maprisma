# 122 • Windows widget verification

The [initial widget run](https://github.com/maprisma/maprisma/actions/runs/52808302910) built the Windows app but recorded 859 passes, two skips and 14 failures. Inspected the readiness changes against main and isolated the widget work against 19188641. No protocol changes. The test workflow remains separate from the candidate.

## Coverage

- Flutter's test engine cannot call Isolate.resolvePackageUriSync. Only flutter_tester.exe with FLUTTER_TEST enabled and the Windows project marker can search this project's build outputs. Installed apps still use their bundle. A Windows test checks exported symbols from both native libraries inside a Dart isolate.
- Screenshot folder verification previously depended on PowerShell loading Microsoft.PowerShell.Security. The native implementation now pins the checked directory chain until the write ends, checks for reparse points and unsafe grants, and creates a new leaf with the user's inheritable permissions. Existing folders retain their permissions. A separate Windows test grants read access only to future child files and verifies no picture is written.
- [Focused Windows run](https://github.com/maprisma/maprisma/actions/runs/52811827243) passed nine dictation and isolate tests and all three terminal and F12 checks. The remaining screenshot assertion in that run still invoked Get-Acl. The final fixture uses the .NET access-control APIs directly, checking owner and inheritance as well as allowed principals.

## Antigravity round 1

- `flutter_app/lib/test_shots.dart:146` and `flutter_app/windows/runner/history_file.cpp:451` — Review raised missing parents for a new screenshot folder. CreatePrivateConfig calls maprisma_history_pin_directory on the parent. The native loop at lines 135–163 opens or creates each missing component and refuses reparse points. Confirmed nested Pictures/Maprisma creation on Windows. The next review included the unchanged native implementation.

## Antigravity round 2

CLEAN.

## Validation

- [Final Windows run](https://github.com/maprisma/maprisma/actions/runs/52811904309) passed the debug build, 1,023 core tests with 20 skips and 875 Flutter tests with two skips. All 14 original widget failures cleared. The candidate app and package files match those tested on the verification branch.
- Linux passed 1,061 core tests with six skips, 874 Flutter tests with one skip, all 1,462 Python tests with resource warnings, all 69 differential cases, type checks, formatting, core analysis, compiled transport validation and a fresh preview bundle audit. Four supervisor and managed-runner failures during a concurrent run cleared on a full rerun. The combined command stopped at 157 existing Flutter deprecated-member infos. Flutter analysis passed with nonfatal infos and the widget suite ran independently.
- Automated tests used synthetic audio and temporary files. Actual Windows hardware, provider discovery and desktop interaction remain with handoff 31.
