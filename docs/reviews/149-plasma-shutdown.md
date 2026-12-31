# 149 · Plasma shutdown and Flutter engine lifetime

## Round 1 (Antigravity, 31 December 2026, first candidate)

1. **Minor** `flutter_app/linux/runner/my_application.cc:232,266,289,363`. The last GTK dispatch could receive a secondary launch or toggle after destruction of the main window. Opening another window could replace the retained engine while a callback still needed its task runner.
   > Fixed in a87528e6. Destruction sets a flag before closing the folder dialog. Both entry points ignore further requests. Hiding or cancelling keeps the window reusable.

## Round 2 (Antigravity, guarded candidate)

**CLEAN**. A separate lifecycle check then found that forcing the application loop to quit left two engine references at process exit. The final change lets GTK finish pending callbacks after its last window closes.

## Round 3 (Antigravity, final source in a87528e6)

**CLEAN**. The Linux runner owns an engine reference through the final event dispatch. The application releases the channel and then the engine during disposal. Task 148's bounded frame drain and the backend approval sequence are unchanged.

## Native regression check

The original 11be0bdf preview crashed on the third ordinary native Wayland close. The process received SIGSEGV after reporting an invalid FlTaskRunner and a failed object reference. The main thread was dispatching a GLib source inside the Flutter Linux library. This failure had a different signature from the earlier XWayland mutex abort. The frame drain alone did not prevent it.

Use the Devel preview and a separate profile on CachyOS Plasma. Set GDK_BACKEND to wayland or x11. Match only the preview PID. Check three ordinary closes, three maximized closes, a rapid close in each state and a final close after two toggles. Verify KWin's maximize state before closing. A toggle must remove the window, then restore exactly one window in the original process. Wait for the process status every time.

For an additional lifetime check, use a temporary GTK module to attach weak notifications to the application and the engine of the visible FlView. From an after-handler on the window's destroy signal, watch for new windows, then request activation and invoke the toggle action. Expect no new window, both weak notifications before process exit and status 0. Keep this instrumented run separate from the ordinary close counts.

## Results on CachyOS Plasma

KWin and Plasma 6.8.4, Wayland session, one 3840 × 2160 display at 200%, Impeller OpenGL. The controls above targeted the isolated Devel preview. Replacing just the runner in a copy of the old bundle held the original Flutter engine and Dart code constant. The full rebuild used Flutter 3.50.4.

| Candidate a87528e6 | Wayland | XWayland |
| --- | --- | --- |
| Runner only, original engine and private session bus | 9 clean exits | 9 clean exits |
| Full rebuild on the desktop session bus | 9 clean exits | 9 clean exits |

All 36 processes exited with status 0. Both toggles behaved as expected in each group. All four separate lifetime checks passed. The previous implicit-view and messenger warnings remain. The test environment also reported an unavailable accessibility bus. There was no further invalid task runner, segmentation fault or mutex abort. These runs cannot rule out every timing-dependent failure.

The shared preview and archived task 148 bundle both passed their 47-file checksum checks. Mixed-scale movement requires another display. Native CachyOS Hyprland, COSMIC and GNOME remain pending. No personal inference or tuning was run.

## Automated checks

- The isolated Linux build, bundle audit, offline type check and six focused shutdown and toggle tests passed.
- The full core suite passed 1,293 tests with nine skips. Core analysis and formatting passed.
- All 69 differential cases and the compiled transport check passed. The combined check stopped at Flutter analysis with 164 existing informational deprecations. Analysis passed with nonfatal infos. The separately run widget suite passed 982 tests with one skip.
- The Python suite ran 1,464 tests with one failure. In the system map comparison the temporary volume's free space changed from 30 GB to 31 GB between snapshots. The same test passed unchanged in isolation. The suite also emitted resource warnings.
