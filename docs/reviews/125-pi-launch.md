# 125 Launch Pi from the desktop

## Round 1 (Antigravity, 2026-12-30, staged against 29e37c0f)

1. **Major** `packages/maprisma_core/lib/src/agent_start.dart:132` Selecting an absolute executable still leaves Pi's runtime and child processes searching the old PATH. They may miss a companion program or find the shim again.
   > Fixed in this branch. Both terminal modes pass the configured PATH with the selected directory first. The embedded test checks what the child finds for Pi.
2. **Minor** `packages/maprisma_core/test/pi_launch_test.dart:46` The initial cases missed a desktop with no Pi command and preservation of other agents' shim selection.
   > Added a desktop with only env on its inherited PATH and a separate Codex case.

## Validation

The original launcher ran the failing shim in an embedded terminal and passed that shim to an external terminal. Both cases passed after the change. The final focused run passed 16 tests. A separate PTY smoke check in a temporary home without a mise default used the real standalone Pi and printed 1.11.0 for --version. No model requests were made.

The combined check stopped after 1,062 passes, six skips and two failures in process group cleanup and project supervisor timing. All five process group tests passed separately. The complete four-worker rerun passed 1,064 tests with six skips. The remaining gates ran separately.

## Round 2 (Antigravity, 2026-12-30, staged against 29e37c0f)

CLEAN. Verified the PATH propagation and the two additional cases. The revised core suite passed 1,066 tests with six skips. Flutter passed 874 tests with one skip. The Linux preview passed the bundle audit, all 69 differential checks passed and the compiled transport check passed.

## Round 3 (Antigravity, 2026-12-30, staged against 29e37c0f)

CLEAN. The requested scope expanded to all Linux terminal agents. The Codex case now verifies that another agent also selects its installed program ahead of a shim. All 16 focused tests passed after generalization.
