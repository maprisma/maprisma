# 158 Optional depth for map cards

Branch `win/map-resize` from `47630005`, handoff #40.

## Goal

Reduce drawing work on slower PCs and machines without GPU acceleration.
Keep the current appearance and line activity by default.

## Routes

Use existing settings routes. Validate optional booleans `three_d_cards`,
`three_d_group_cards` and `hover_icons` in `flutter_map_layout` in Dart and the Python reference.

## UI

Under Settings → Map, keep 3D map layout as the master switch. Offer separate
switches for cards and group cards, both on by default. Group cards include
category panels. Explain the performance option in all eight languages and
Help manuals. Keep animated lines, their styling and their frame rate independent
of both card switches.

## Acceptance

Test old layouts, persistence, invalid values and independent switches.
Check editable and read-only views, category panels, activity lights, line
styling and preserving preferences across master switch changes. Align the
three-dot menu and pin vertically at the original pin position on both flat
and 3D cards, 13 logical pixels from the right edge.

Highlight the hovered card symbol with a small, borderless darker circle.
Keep the highlight inside the card and preserve icon geometry and actions.
Give it a separate Settings → Map switch that defaults on in both flat and
3D modes. Check pointer movement, exit, light and dark themes, and persistence.
