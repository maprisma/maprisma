# Maprisma 3.0.0 for Linux

## Round 1 (Antigravity, 2026-12-31, commit ad1d529d)

**CLEAN**. Read-only review of changes since the task 149 shutdown fix. Checked the ownership, permissions and directory guards for Linux tuning programs, direct loopback requests without redirects, Claude bridge compatibility and consistent application versions.

## Release verification

- The targeted selection included all suites because the version files changed. Before review, 28 focused tests, Dart analysis, helper export and whitespace checks passed.
- The full run reported 1,280 core passes, 10 skips and 14 failures. Each failure passed on a targeted rerun. Usage and dictation fixtures ran in a separate filesystem view without the host's Omarchy collectors or Superwhisper. The feature cache test passed with a clean home. The queued-message supervisor test passed on its own. No assertions were weakened.
- Completed the remaining checks separately. Flutter analysis had 164 existing informational messages with no errors or warnings. The widget suite passed 982 tests with one skip.
- Verified checksums, shared libraries and the bundle gate on the unpacked archive and extracted AppImage. Both compiled cores accepted all 27 signed add-ons and listed Reports, Ask AI and AI Project Center. Both applications rendered and closed with status 0 on a private headless Sway session. Existing Flutter shutdown warnings remain.
- Rebuilt all eight manuals with Chromium and PyMuPDF for bookmarks, metadata and page labels. Some translations trail the English manual. The four release screenshots use real Flutter widgets with example data.
- The version check reported the older Windows checkout, the previous public release and open handoffs. This release intentionally keeps Windows at 2.5.0. The tag is 3.0.0 to leave the automatic Windows build on v-prefixed tags unchanged.
- The Python reference suite ran 1,464 tests. Three account-usage fixtures and one skills parity fixture failed in the host environment. Both affected modules passed in isolation, 29 tests in total. The reference suite emitted resource warnings. Offline type checking reported no errors or warnings.
- The archive and AppImage have separate SHA-256 files. The archive reports glibc 2.34. AppStream validation passed with an informational message in an older entry. The existing signed adapter set still has the previous Muse installer and lacks Antigravity effort presets.
- All 69 Dart and Python differential cases passed. The compiled transport check passed without a Python fallback.
