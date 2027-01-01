# Optional depth for map cards

## Round 1 (Antigravity, read-only, 2027-01-01, base 47630005)

Reviewed the implementation, both layout validators, test changes, UI strings
and manual additions. All nine focused Flutter tests and 18 foundation tests
passed. The new checks cover independent card and group settings, the master
switch, line styling and the moving light clock.

CLEAN

## Round 2 (Antigravity, read-only, 2027-01-01, base 47630005)

Rechecked the supplied changes after updating the manual section stamps.
All eight narrow localized Settings checks passed at 2× scale. The compiled
Windows debug and release workers retained both choices after restart and
refused invalid values.

CLEAN

## Round 3 (Antigravity, read-only, 2027-01-01, base b910449f)

Checked the follow-up alignment of the title menu and pin. The new assertion
reproduced the offset before the fix and passed on agent and provider cards
with each of the four combinations of depth settings. All 98 focused tests
passed.

CLEAN

## Round 4 (Antigravity, read-only, 2027-01-01, base 7417a263)

Checked the requested move to the original pin position. The regression test
measures the visible icons within the card face. It first detected an inset of
28 logical pixels. Both icons now sit 13 logical pixels from the edge. All
108 focused tests passed.

CLEAN

## Round 5 (Antigravity, read-only, 2027-01-01, base 7eeaf0f1)

Reviewed the optional icon highlights, settings validation, tests and map
integration. The app accessibility test caught an unlabeled group sort button
during development. It passed after restoring the localized semantic label.
Light and dark pointer tests and all eight narrow localized Settings checks
passed.

CLEAN

## Round 6 (Antigravity, read-only, 2027-01-01, base 7eeaf0f1)

Rechecked the popup buttons after the visual check found an extra Material
hover fill. The new assertions verify that only the custom circle remains
when enabled. All 110 focused tests passed.

CLEAN

## Round 7 (Antigravity, read-only, 2027-01-01, base 697cab58)

Checked the regenerated core translation table and all eight Help PDFs.
The table adds only the four new strings per translated language. Each PDF
includes the two new paragraphs in the map editor chapter. Page counts and
contents pages are unchanged.

CLEAN

## Round 8 (Antigravity, read-only, 2027-01-02, base 64e8f5e6)

Checked the light gray default, contrast on dark cards, hover placement,
the regression tests and the eight updated Help translations.

CLEAN

## Round 9 (Antigravity, read-only, 2027-01-02, base 64e8f5e6)

1. Minor, `flutter_app/lib/settings_view.dart:241`. Selecting “Theme related”
   let Material draw its checkmark and scrim over the border colour sample,
   obscuring the colour the circle would use.

   Fixed by disabling the checkmark on this chip. Its background and selected
   state still show the choice. The settings test checks both properties.
   No further findings on the saved layout, theme tracking, custom RGB dialog,
   hover rendering or localisation.

## Round 10 (Antigravity, read-only, 2027-01-02)

Rechecked the selected chip and its regression test. The sample remains
visible. Flutter analysis and the 116 focused widget tests passed.

CLEAN

## Round 11 (Antigravity, read-only, 2027-01-02, base e3f0bc22)

Windows verification found that the title bar handler applied only the
dark-mode flag. The system frame could differ from the hover circle even
though Flutter sent the correct border colour. The runner now validates
the RGB string and applies it with `DWMWA_BORDER_COLOR` on Windows 11.
Older Windows versions keep the system frame.

To recheck, use a restored window with the native skin. Select **Theme
related** in Settings → Map. Compare the thin outer frame with the hover
circle on the menu and pin, then switch between light and dark themes.
Repeat with flat and 3D cards. A fixed colour should stay fixed.

Debug and Release frame pixels at 192 DPI matched the light and dark
hover colours in the Windows widget checks. Antigravity reviewed the
runner change.

CLEAN
