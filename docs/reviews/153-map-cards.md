# 153 Map cards and viewport

## Round 1 (Antigravity, 2027-01-01, eb6978d7)

1. **Major** `flutter_app/lib/main.dart:5377` Agent Details opened a server or skill without showing the result because the map was hidden.
   > Fixed in 09770471. Compare the originating screen and selected agent. Use the existing review outside the map. Added an app test.
2. **Minor** `flutter_app/lib/main.dart:5413` The reviewer suspected access switches could run during another operation.
   > The existing guard checks _keysBlocked, which includes _navigationBlocked and _busy. Clarified the distinction between an external operation and the review's own busy state in 09770471.
3. **Minor** `flutter_app/lib/map_editor.dart:1053` Removing a focused card could leave priority sorting deferred indefinitely.
   > Fixed in 09770471. Discard vanished focus and hover IDs and re-evaluate pending order.

## Round 2 (Antigravity, 2027-01-01, 09770471)

CLEAN. Confirmed the review fixes, exact catalog matching and partial skill totals.

## Round 3 (Antigravity, 2027-01-01, c5d0417a)

CLEAN. Verified the header icon semantic label and the zoom cache resolution, limits and invalidation.

## CachyOS validation

- Core suite passed with 1,306 tests and nine skips. All 69 differential cases and the compiled transport check passed. The updated variant and skill tests passed in a focused run of 14 cases.
- The combined check stopped on 166 Flutter deprecation notices, also present on the isolated pre-redesign build. The separate Flutter run passed 1,013 with one skip and four failures. Updated the three disclosure tests to open Settings and Help, and fixed the icon label found by the accessibility test. All four passed on rerun. The final focused app and map selection passed all 17 tests. Cache, groups and snapshot tests passed all 34.
- Linux preview build, bundle inspection, protocol tests and type checking passed. The private Xvfb fixture at 125% zoom with hover and lights went from 11.4 to 18.5 fps in the second ten-second sample after caching settled content at the display resolution. This software rendering check is machine-specific.
- Native Windows validation is outstanding. Check the actual branch SHA on Windows before starting because the version matrix showed an older clone.
- Python suite passed 1,464 of 1,465 initially. The system-map parity fixture saw free disk space change by 1 GiB between samples. It passed in isolation.
