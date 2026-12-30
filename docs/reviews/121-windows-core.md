# 121 • Windows core readiness

Compared the readiness branch with main and isolated task 121 against d33307fe. The baseline [Windows core run](https://github.com/maprisma/maprisma/actions/runs/52785526783) had 990 passes, 20 skips and 29 failures. The separate verification branch contains the CI workflow. No GUI routes or public protocol changes.

## Implementation and coverage

- Windows project clients use a private, atomically published endpoint under the existing store lock. The client checks ownership of the exact loopback connection and verifies the server greeting before sending any project details. The server verifies the token and operation allowlist. Tests cover invalid credentials, stale listeners, linked directories, two simultaneous clients, a busy store and cleanup. Linux retains its Unix socket.
- The [first focused Windows suite](https://github.com/maprisma/maprisma/actions/runs/52808332625) passed 99 of 100 tests. The remaining failure involved two project clients. [All 11 project tests](https://github.com/maprisma/maprisma/actions/runs/52808716146) passed after the transport change.
- Windows now uses private files for job recovery, migration and skill staging. ACP reads use a pinned single-link handle. Write checks cover the confined workspace, hard links and a junction into another directory. Windows history reads use the file identity and bounded reads from the opened file. Process-descriptor attribution is Linux-only and reports unavailable elsewhere.
- Tests use Windows ACLs and process fixtures, platform paths, the Windows update allowlist and real desktop launcher selection without opening a viewer. The HTTP fixture waits for request headers before replying, avoiding premature close while retaining the slow-response deadlines.

## Antigravity round 1

1. `lib/src/features/acp_client.dart:318` — Review raised missing parents for ACP writes. Verified that `withPinnedWindowsDirectory` uses `history_file.cpp:135–163`, which creates missing components and pins them. The Windows test writes `sub/out.txt` under a new parent and passed.
2. `test/help_test.dart:40` and `test/adapters_test.dart:416` — A directory junction could be rejected on file type alone. Replaced these fixtures with symbolic links to valid regular files.
3. `test/mcp_updates_test.dart:102` — An argument capture exists only in the Windows fixture. Limited that assertion to Windows and retained the non-Linux token-log check.

## Antigravity round 2

1. `test/support/test_link.dart:25` — Standard Windows users may lack the symbolic-link privilege. The two file-link checks now run separately and report a skip only for Windows error 1314. All other errors fail the test. The rest of the adapter and manual tests still run.
2. `lib/src/features/acp_client.dart:319` — Confirmed parent creation as in round 1 and provided the native implementation context to the reviewer.
3. `test/project_ipc_test.dart:176` — A stale listener can receive a Windows connection reset during rejection. The fixture retains all received bytes and permits only error 10054 during the read. It still requires zero request bytes.

## Antigravity round 3

CLEAN. During Linux validation a scheduling test encountered a busy store immediately after shutdown. A duplicated file descriptor reproduces delayed lock release even with close-on-exec. The owner now explicitly unlocks on Linux at shutdown and detach, after it finishes using the store. A regression test keeps a duplicate descriptor alive while the next owner opens the store. Portable storage retains its existing close behavior.

## Antigravity round 4

CLEAN after the Linux lock change. The 273 focused project tests passed. The full Linux core rerun at normal parallelism passed 1,061 tests with six skips.

## Validation

- [First complete Windows run](https://github.com/maprisma/maprisma/actions/runs/52808811262) passed 1,021 core tests with 20 skips. [Second complete Windows run](https://github.com/maprisma/maprisma/actions/runs/52809248705) passed 1,023 with 20 skips after separating the file-link tests. All 29 original failures cleared.
- Linux passed 874 Flutter tests with one skip, all 69 differential cases, core analysis, formatting, type checks, the compiled transport check and the preview bundle audit. Flutter analysis passed with nonfatal infos. The Python suite ran 1,462 tests with resource warnings. Six failures overlapped an incomplete IPC edit. All eight tests in those six modules passed on rerun.
- [Candidate Windows core and debug build](https://github.com/maprisma/maprisma/actions/runs/52809769391) passed together, including the lock changes. 1,023 tests passed and 20 skipped. Application and core source matched the candidate. A Linux-only cleanup in project_git_test.dart differs on the verification branch.
- The combined Linux check passed core tests and transport checks on rerun, then stopped at the 157 existing Flutter deprecated-member infos. The separate Windows widget pass exposed 14 failures tracked in task 122.
