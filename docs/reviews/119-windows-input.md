# 119 • Windows input and diagnostics

Inspected the readiness changes against main and isolated task 119 against f7194601. No UI or protocol changes. The test-only workflow remains on the verification branch.

## Round 1 • Antigravity

CLEAN. The [focused Windows run](https://github.com/maprisma/maprisma/actions/runs/52782806989) passed 40 of 41 tests. The task executable assertion built a mixed-separator path. The fixture now joins the directory using the platform path library.

Added a guard and regression check for starting another recording during transcription, a native handle finalizer, a fallback stop on driver reset failure and explicit Windows curl executable selection with default configuration disabled.

## Round 2 • Antigravity

- `lib/src/dictation.dart:1219` — Review suggested that uppercase PATHEXT entries or on-disk filenames could cause the executable check to reject curl. Verified `lib/src/desktop.dart:43–60` constructs the path with literal lowercase suffixes and returns the same string after stat. Neither PATHEXT nor on-disk casing changes the returned path. Retained the check to exclude command scripts.

## Coverage

- Ask AI tests use private settings and a local Dart update worker. Task tests check preview identity, file privacy, pruning, NUL removal and rejection of linked folders.
- Native Windows capture uses the default input and writes private mono 16 kHz WAV files. Synthetic samples and a local executable exercise model selection, target pinning, credential handling, cancellation and cleanup. The probe checks capability without starting the device. Physical microphone capture, permission denial and discovery of installed speech providers require a Windows desktop.

## Round 3 • Antigravity

CLEAN after including the executable lookup implementation in the review context.

## Validation

- Linux passed 1,059 core tests with six skips on a two-job rerun after one Project Center failure during the combined check. All 874 Flutter tests passed with one skip. Formatting, core analysis, type checks and compiled transport validation passed. Flutter analysis passed with nonfatal infos and 157 existing deprecations.
- Python passed 1,461 of 1,462 tests on the first run with resource warnings. The model file parity test encountered a transient Dart compilation error during editing and passed on its own after correction. The differential run also overlapped the edit and passed all 69 cases on rerun.
- [Windows core](https://github.com/maprisma/maprisma/actions/runs/52783193691) recorded 981 passes, 20 skips and 38 failures. Compared with [task 118](https://github.com/maprisma/maprisma/actions/runs/52780204360), all nine targeted failures cleared. Three Linux recorder scenarios now have explicit Linux selection and four Windows tests exercise the Windows path. The only returning failure was the unrelated HTTP deadline test for two normal replies.
