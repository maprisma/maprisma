# Linux relaunch while Maprisma closes

## Round 1 (Antigravity, 2027-01-02, task/162-linux-relaunch)

1. **High** `flutter_app/lib/main.dart:1414` An updater can enter the close path without a GTK delete event, leaving the bar action enabled while the backend stops.

   The Linux close path now signals the runner before the first asynchronous shutdown step. The GTK handler still catches the initial delete event before Dart runs.

2. **High** `flutter_app/lib/main.dart:1417` An exception while asking about unsaved work could leave the app marked as closing.

   Linux resets the close flag on an exception. Cancellation and error paths both re-enable the action. The cancellation test checks that pending edits remain.

3. **Medium** `flutter_app/linux/runner/main.cc:18` A retry could discard the other launch arguments.

   The retry removes only the toggle argument. Presenting the existing window after cancellation avoids hiding it again.

## Round 2 (Antigravity, 2027-01-02, task/162-linux-relaunch)

**CLEAN**

## Linux validation

An isolated D-Bus session and a headless Sway compositor reproduced the lost launch on 3.2.2 at 0, 10 and 21 ms. During the first fix, removal of the GTK action interface before the application name was released also caused a registration error. The runner now retries transient registration failures and leaves permission errors alone.

On Omarchy x86-64, all ten archive and five extracted AppImage close and relaunch cycles passed. The AppImage runtime also passed hide, show, close and immediate relaunch. A D-Bus test owner confirmed that a waiting toggle presents the window after cancellation. Both bundles launched and passed bar hide and show checks under Xvfb on Ubuntu 24.04.
