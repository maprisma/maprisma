# 148 · Linux shutdown

## Round 1 (Antigravity, 31 December 2026, first candidate)

1. **Minor** `flutter_app/lib/linux_window_binding.dart:23` and `flutter_app/lib/main.dart:1521`. A timeout on the whole drain allowed a late first completion to submit work after GTK started destroying the window.
   > Fixed in 11be0bdf. Each wait now has its own 500 ms deadline. A timeout ends the loop. A late completion only disposes the image and picture. The stalled-renderer test completes the first operation late and checks that no second operation starts.

## Round 2 (Antigravity, final changes in 11be0bdf)

**CLEAN**. Confirmed close ordering, cancellation, failure, late completion and platform scope.

## Native verification

On Omarchy 4.6.3 with Hyprland 0.57.2, Flutter 3.50.3 and a single 3840 × 2160 output at 200%, the 9b5a2eff preview aborted on all three XWayland closes, once tiled and twice maximized. GLib reported a locked or uninitialized mutex. The stack led from GTK disposal through the Flutter Linux library to g_mutex_clear. Three native Wayland closes exited normally.

Flutter's OpenGL renderer holds a frame mutex during presentation and clears it during disposal. After approved shutdown, the Linux binding stops submitting frames and queues two small offscreen operations on the raster thread. The engine can queue two frames and yield between them. This is a bounded workaround for the observed race. Recheck it when upgrading Flutter. A stalled renderer may still outlast the deadline.

With 11be0bdf, all eight native Wayland and eight XWayland processes exited with status 0. Each backend covered three tiled and three maximized closes plus a quick close in each state. Used isolated profiles, private session buses, background workspaces and compositor close requests targeted at the preview. The implicit-view and messenger warnings persist. No renderer abort was observed. No personal inference or tuning was run.

The shared preview was refreshed and the previous bundle archived. Both manifests verified. The Linux bundle audit, runtime library checks and both desktop adapter service checks passed. Native CachyOS Hyprland, COSMIC, GNOME, Plasma shutdown retest and mixed-scale displays remain open. The plugin and Windows checks follow those sessions.

## Automated checks

- The first candidate passed 177 focused widget tests with one skip. After the timeout change, all five shutdown tests passed again. The tests cover refusal, retry, order, cancellation, disconnected cleanup, failure and a stalled operation that completes late.
- Formatting, core analysis, eight protocol tests, offline type checking and compiled transport passed. The default changed-file check stopped at Flutter analysis on 164 informational deprecations. Analysis with nonfatal infos reported no warnings or errors.
- The core suite passed 1,279 tests with ten skips and 13 failures. All 13 passed unchanged on a serial rerun in a private environment without the host's usage collectors, agent executables, dictation tool or XDG directories.
- The full widget suite passed 982 tests with one skip. It started before the timeout refinement. The five shutdown tests on the final source include the new late-completion assertion. All 69 differential cases passed.
- Separate toggle checks on the final shared bundle passed on Wayland and XWayland. In each private session, two toggle invocations hid and restored one window on the same process, then a compositor close exited with status 0.
- The Python reference run had five failures in 1,464 tests. Three agent details checks, item details parity and terminal parity all passed unchanged on an isolated foreground rerun. The full run also printed resource warnings.
