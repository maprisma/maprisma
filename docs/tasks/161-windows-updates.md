# 161 Windows self-updates

Branch win/self-updates

## Goal
Identify the running build from its packaged metadata. Find a newer compatible Windows release even when GitHub lists a Linux-only release first.

## Routes
No protocol changes.

## UI
Use the existing Updates section to show the installed version and confirm an update. Save work before closing the current instance.

## Acceptance
Verify Windows package identity and checksum before installation. Read the correct version from a portable ZIP and an installed build on Windows. Retain the Linux updater. Keep the Windows installer and portable archive on the same release as the Linux packages.
