# 110 • Local model selection and provider diagnostics

Read-only Antigravity reviews on 2026-12-30 covered the changes from 4c264bb0 through 0b50667f. The design review recommended distinguishing estimates from measured speeds, showing the limits of each provider and keeping confirmation before changes.

## Round 1 • Antigravity • 5ef46bcc and implementation patches

1. **Medium** `packages/maprisma_core/lib/src/model_guard.dart:77` Looking only in System32 for NVIDIA tools would lose VRAM readings on legacy Windows drivers using the NVSMI folder.
   > Fixed in 95769c5c. Check both absolute paths without searching the working directory.
2. **Low** `packages/maprisma_core/protocol/routes.json:1518,1587,2092` Running the draft migration twice duplicated three route notes.
   > Fixed in 7c8bb987. Removed duplicate notes and regenerated the documentation.

The initial browser and diagnostics patches were CLEAN.

## Round 2 • Antigravity • 95769c5c and GUI patch

Core and protocol recheck CLEAN.

1. **Medium** `flutter_app/lib/main.dart:2796,5565` A refused measurement might disappear before the diagnostic card returns.
   > The review wrapper checks navigation independently of the measurement result. A new integration test reproduced the hidden refusal because a generic success card was waiting for dismissal. Fixed in 0b50667f. Diagnostics shows the reason inline.

## Round 3 • Antigravity • GUI patch

1. **Medium** `flutter_app/lib/main.dart:5565` Configuration could still present a generic success card for a refused measurement.
   > Fixed in 0b50667f. Both callers handle the measurement result. Configuration shows a closable explanation and preserves drafts. The eight focused tests cover refusal, cancellation, preview, and returning to the editor.

## Round 4 • Antigravity • 0b50667f

CLEAN

## Checks

The full Flutter run passed 872 tests. After adding the refusal regression, eight focused tuning tests passed. The Dart suite passed 1,048 tests and skipped six. Two unrelated Project Center tests failed in that run and passed in a serial retry. Core analysis, protocol tests, Python type checks, 69 differential cases and the compiled transport check passed. The Python run had one failure in 1,462 tests. The terminal parity test passed when rerun with the inherited SIGQUIT disposition reset to default. The isolated Linux build and bundle check passed. Flutter analysis reported 157 Material deprecation notices. No live model download, helper request or GPU benchmark was run. Native Windows checks remain in handoff 28.

## Windows follow-up (Antigravity, 2026-12-30, patch over 419d28d9)

CLEAN in separate read-only reviews of the Dart and fixture changes for tasks 109 and 110 and of the Windows runner shutdown fix.

Windows x64 Debug and Release builds passed. The native tray test reproduced a crash on Quit before the runner fix. Both builds then restored on a second launch, hid on close and quit with exit code zero. The Flutter suite passed in partitions with 873 passes and two Linux-only skips. All 254 failing Windows core cases also failed by name on db01988f. The focused prompt, model browser, diagnostics and scheduler runs passed with 16 platform skips.
