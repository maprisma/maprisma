# Compare local setups

## Round 1 (Antigravity, 2026-12-31, commit 5eb0642b)

1. **Minor** `flutter_app/lib/main.dart:6620–6623` A setup can change after Preview opens. Confirming Apply refuses the write but reopens the stale Tuning form, clearing the warning.
   > Fixed in 9e995989. Exit the review loop before displaying the warning. A regression changes the selected connection revision after Preview opens and checks for a visible warning and no write request.

## Round 2 (Antigravity, 2026-12-31, commit 9e995989)

1. **Major** `flutter_app/lib/main.dart:6633` Confirming Apply replaces the review with a progress card. When the last check refuses the write, the nonclosable card blocks navigation.
   > Fixed in 1fe82a6f. Release the card on refusal. The expanded regression failed on the leftover Preview title before the fix. It now verifies the card disappears and Diagnostics can reopen.

## Round 3 (Antigravity, 2026-12-31, commit 1fe82a6f)

CLEAN. The reviewer confirmed that a refused write clears the modal progress card and that the regression checks navigation and the absence of a write.

## Linux checks

- Protocol verification and contract tests passed. The focused run passed 68 core and 72 Flutter tests. The app regression for a setup change while confirming Apply also passed after the final fix.
- Formatting, core analysis, offline type checking, the AOT transport check and all 69 differential cases passed. Flutter analysis reported 162 nonfatal deprecation notices.
- The full offline check stopped at the core tests under a CPU quota with 1,100 passes, 10 skips and 50 failures. The serial retry passed 37. The remaining 13 matched the baseline test names in dictation, feature discovery, map and usage checks.
- The Python suite ran 1,462 tests. The four failures repeated on retry and matched the previous baseline in agent details and item detail parity.
- The eight manual sources include the new comparison workflow. The packaged PDFs have not been regenerated.
- Flutter ran 923 passing tests, one skip and one failure. The project view test reported a missing ink sparkle shader while a second Flutter job was using the same build directory. All 18 tests in that file passed when run alone. The edited app and regression file passed the final format and analysis checks with three nonfatal deprecation notices.
- Two real comparisons on Linux used the same Qwen3.5 0.8B Q8 GGUF at 65,536 tokens. Each first cancelled a job, then completed nine trials. Pi on llama.cpp passed all six rounds. Hermes on Ollama passed one round in the first run and none in the second. OpenClaw on Ollama passed none. Both missed exact answers. The packaged worker reported all paired medians, including 784 ms for Pi. The two temporary services stopped. These short trials include CLI startup and do not establish maximum context or sustained throughput.
- The Linux preview built and passed its bundle audit. The live comparison used the packaged worker before the final UI-only fix. The final package repeated Preview, Apply and Undo twice with disposable Pi and llama.cpp settings. The first attempted check used a renamed copy that failed worker discovery. With the shipped filename both runs verified a read-only preview, two changed files and byte-identical restoration of all three tracked files. The 262,144-token proposal for the small model remains untested.
