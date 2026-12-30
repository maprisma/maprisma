# 124 • Windows tests without Unix permission tools

## Desktop evidence

Windows verified the 2.5.0 candidate at `8877a2e8` in a clean worktree under a filtered user token. Folder discovery, junction exclusion, apply and restart worked. The model browser returned Qwen3 variants. A widget test intercepted the selected request before transfer and retained the exact non-default file and size. The ordinary download arrow starts the operation directly. No weights were downloaded. Model ownership used a simulated provider inventory. No live inference or transcription was performed.

Windows passed the Release build and 875 widget tests with two skips. The core suite reported 1,002 passes, 38 skips and seven failures when chmod was absent. The Windows tester verified the five proposed guards in a disposable copy with all 53 affected-file tests passing. The Linux change applies those guards without changing application code or skipping any test.

## Antigravity review

CLEAN. All five unconditional invocations now run only outside Windows. The other three calls in the provider configuration file were already inside Unix branches.

## Validation

- Linux formatting and core analysis passed. All 56 focused tests passed.
- The combined check stopped after 1,060 core passes and six skips. The archive expansion test correctly rejected the input but measured a 75,898,880-byte process-wide peak increase during the parallel run. All six archive tests passed in isolation with the original 64 MiB threshold.
- The full Linux core rerun with four workers passed 1,061 tests with six skips. All 69 differential cases and the compiled transport check passed. Flutter analysis reported the same 157 informational findings and no warnings or errors.
- [Windows core verification](https://github.com/maprisma/maprisma/actions/runs/52827469517) passed 1,027 tests with 20 skips after confirming chmod was unavailable. The verification branch at `f10b2bdd` and the candidate at `64b62011` had identical package and Flutter trees.
- The Linux preview built successfully and passed the bundle audit.
- Python type checking passed. The initial 1,462-test run had five failures with the temporary directory on the project filesystem and SIGQUIT ignored. All 54 tests in the four affected modules passed with TMPDIR set to /tmp and the default SIGQUIT disposition. This restores separate filesystems for the copy test. No test expectations were changed.
- Flutter formatting passed. The Linux widget suite passed 874 tests with one skip.
