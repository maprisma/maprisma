# 149 · Keep the Linux Flutter engine alive through event dispatch

## Goal

Close the map reliably on Plasma. The task 148 preview crashed on a normal Wayland close. GLib reported an invalid FlTaskRunner during shutdown.

## Routes and UI

No changes. Keep the existing confirmation, backend shutdown and bounded frame drain. Hiding the window must remain reversible.

## Acceptance

- Exercise ordinary, maximized and rapid closes in a native Plasma session with Wayland and XWayland. Check process exit codes and Flutter task runner diagnostics.
- Toggle the isolated preview twice and verify a single window on the original process. Retain the cancellation and retry tests.
- Keep the installed app and personal settings untouched. Use no personal inference or tuning.
