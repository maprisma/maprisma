# 145 · CachyOS agent installation previews

## Round 1 (Antigravity, 2026-12-31, changes in a6454faa and 2bf83167)

1. **Minor** `flutter_app/lib/agent_action_dialog.dart:120`. The diff did not include translations for the manual installation message.
   > The existing message is present in all seven translation dictionaries and the Flutter asset generator. English uses the source text.
2. **Minor** `tests/test_flutter_agent_actions.py:96`. The stale approval check might depend on Pacman being installed on the test host.
   > The shared fixture at line 31 already mocks the standard library's executable lookup for both modules. The first manager is Pacman.

## Round 2 (Antigravity, 2026-12-31, same changes)

**CLEAN** after checking the translation sources, shared test setup and package manager order.

## Native Plasma checks

- CachyOS with Plasma and KWin 6.8.4 on Wayland, one 4K screen at 200%. The development preview started and reactivated a single window. Restoring from maximized, keyboard focus, Esc, the GTK folder picker and both shared locations worked. Map and review controls remained accessible at 558 × 571. A second display was unavailable.
- The initial Hermes review offered a privileged Pacman install. The local package databases lacked both Hermes and OpenClaw. The rebuilt preview showed manual guidance for each with no install command or approval token. No package was installed. Disposable managed agent repair and update previews remained runnable. External installations received guidance.
- Generic external terminal dispatch reached a real TTY with the expected working directory through the desktop resolver and through explicit Konsole selection. Staged desktop entries confirmed shared Codex detection required protocol registration. Launch rules denied both aliases. No browser or desktop client was opened.
- Diagnostics and Tuning were available through Details. The temporary Ollama choice reported a stopped service. An isolated Pi connection showed an unavailable model and empty goal history. No inference or tuning was run. The signed add-ons and settings were unchanged.
- Both builds logged Flutter shutdown warnings concerning removal of the implicit view and a messenger without an engine. The processes exited successfully and restarted. Native Hyprland, COSMIC and GNOME checks remain open before the plugin and Windows work.

## Automated checks

- The isolated Linux build and bundle audit passed. Core analysis, formatting, protocol validation, offline type checking and the compiled transport check passed.
- The core suite passed 1,285 tests with nine skips. Flutter passed 978 with one skip. Flutter analysis returned 164 informational deprecations, with no warnings or errors.
- The combined check stopped with signal 15 during the numeric fixtures. Running the remaining fixtures separately completed all 69 differential cases successfully.
- The focused checks passed 50 core tests, 71 widget tests, 14 agent action tests including parity and 13 recipe tests.
- The full Python run had one failure in 1,464 tests. The task 144 reference backend named the two supported CLIs directly. Moved that check into the existing agent registry. All 28 tests in the agent facts and backend modules then passed, along with type checking. The full Python run was not repeated. The reference change has no effect on the preview binary.

## Reference follow-up (Antigravity, 2026-12-31)

**CLEAN**. The registry property retains the session eligibility check and keeps CLI names out of the reference backend.
