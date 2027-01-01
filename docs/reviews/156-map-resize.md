# AI Map fit, mouse navigation and resize

## Round 1 (Antigravity, read-only, 2027-01-01, base ef0a2089)

Initial centred zoom, resize, column selection and benchmark changes.

CLEAN

## Round 2 (Antigravity, read-only, 2027-01-01, base ef0a2089)

Reviewed the implementation and tests separately after adding the wheel preference.

1. **High** `flutter_app/lib/map_editor.dart:1756` A drag might snap Fit to 30%.
   > Author: Flutter applies that limit during scale gestures, which are disabled.
   > Added a mouse drag test at Fit and while zoomed in below 30% in
   > `flutter_app/test/map_snapshot_test.dart:153`. Both retain their scale.
2. **High** `flutter_app/lib/map_zoom.dart:94` Resizing might reuse the old translation.
   > Author: the unchanged centre calculation was outside the diff context.
   > The panned centre test at `flutter_app/test/map_editor_test.dart:3683` passes.
3. **High** `flutter_app/test/scan_settings_test.dart:81` The test excerpt omitted
   the switch, validators and translations.
   > Author: included the implementation in the follow-up. Checked persistence
   > across independent compiled worker processes and all eight bundled labels.
4. **Medium** `flutter_app/test/map_editor_test.dart:3683` Nested scrolling coverage.
   > Author: the existing smart card test at line 3981 scrolls an overflowing
   > field and checks the map transformation stays unchanged.
5. **Low** `flutter_app/test/map_editor_test.dart:4072` Filtered column prompt transfer.
   > Author: the test still hides Models, sends the prompt there and verifies it opens.
6. **Low** `flutter_app/lib/map_zoom.dart:54` A zero scale could make the transform singular.
   > Author: empty viewports return before framing. Both padded bounds are
   > finite and positive. An arbitrary floor could crop long columns.
7. **Low** `docs/manual/manual.html:320` Plain wheel scrolling moved out of the list.
   > Author: the tip at line 337 explains both modes and the shortcut table
   > at line 1509 retains the default wheel action.

## Round 3 (Antigravity, read-only, 2027-01-01, base ef0a2089)

Implementation with unchanged context, regression tests and localized text.

CLEAN

## Round 4 (Antigravity, read-only, 2027-01-01, base ef0a2089)

Changing filters in Settings while the map is unmounted now restores Fit.
The regression at `flutter_app/test/map_editor_test.dart:3918` failed before
the change to controller state in `flutter_app/lib/map_editor.dart:133` and passes after it.

CLEAN
