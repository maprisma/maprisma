# 160 Linux updates

Branch task/160-linux-updates

## Goal
Report the running Linux version and offer a verified update when available.

## Routes
No protocol changes.

## UI
The existing Updates menu uses the shared Linux updater. The installation chapter explains which installations support in-place updates.

## Acceptance
Compare the installed version with stable Linux releases, ignore older cached versions, and verify AppImage replacement or hand off a managed package to Settings. Keep the Windows updater unchanged. Run the updater widget tests, kit tests and Linux package checks.
