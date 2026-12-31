# 146 · Activity on the visible map

## Round 1 (Antigravity, 31 December 2026, 665c4fdd and GUI changes in afbb1d2b)

**CLEAN**. Read-only review covered the shared pause setting, the rollout reader and its limits, and the per-agent pulse and line clock. The analyzer subsequently suggested a null-aware entry for hidden agents. Applied in c819cb20 and reran the working-agent widget tests.

## Behavior verified

- A visible map continues scanning by default when another window has focus. Explicit pause, lights off, manual scans and reduced motion remain available. A working agent with no visible connection pulses independently. A running idle agent has no pulse. Reduced motion keeps a steady dot.
- The reader starts with 64 KiB, checks up to 4 MiB on a cold read and tracks appended data using metadata and a single activity flag per file. Extended reads have a shared 12 MiB budget per scan. Tests cover 700 KB before first observation, 4.9 MB over successive scans, quiet open files, completion, cancellation, truncation and stale sessions. A cold start or a single gap beyond the lookback can still miss a turn with no other signal.
- On Plasma, a separate test window held focus through the idle → working → idle sequence. The isolated XWayland preview used synthetic process and session metadata, a simulated sign-in and the Astra model choice. Both visible connections lit during the turn, including after 700 KB of output. They went dark again while the process remained open. No user inference or tuning was run.
- A maximized XWayland close once aborted in the Flutter GTK engine while clearing a mutex. The repeat succeeded. All three native Wayland closes succeeded, with the prior implicit-view and messenger warnings. Keep shutdown on the desktop checklist.

## Validation

- Core analysis passed. The core suite passed 1,288 tests with nine skips. The 98 focused Flutter tests passed. The full Flutter suite passed 979 tests with one skip. Flutter analysis returned only the 164 existing Material deprecation notices.
- The combined check stopped with signal 15 after 68 comparison cases. The final case passed separately. All 69 case names match the fixture inventory. The compiled transport and offline type checks passed.
- The Python suite ran 1,464 tests. The only failure was the system map parity check. Free space changed from 29 to 30 GB between the two snapshots. The same test passed on a separate temporary volume and again under default conditions, without any test changes.
- The eight localized manuals rebuilt. The isolated Linux build and bundle audit passed. The final preview at c819cb20 passed its checksum check, native startup and close, and the isolated Codex → provider → model activity check. The previous preview is archived and the signed desktop add-ons are unchanged.
