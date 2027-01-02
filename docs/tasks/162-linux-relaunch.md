# 162 Linux relaunch during shutdown

Branch task/162-linux-relaunch

## Goal
Reopen Maprisma on the first request while its previous Linux window is closing.

## Routes
No service changes. The Linux runner receives close and cancellation notifications on the existing window channel.

## UI
Keep the current behavior of an ordinary close, Escape, the bar and the unsaved work dialog.

## Acceptance
Close an idle window and immediately launch again from the bar or the desktop. Exactly one window must remain visible. Cancellation must retain edits and restore toggling. Check the release archive and the AppImage. Keep the Windows release unchanged.
