# 156 Keep the selected map in view

Branch `win/map-resize` from the desktop candidate in handoff #40.

## Goal

Fit every selected column and its cards in the available width and height.
Keep the same area centred when the user zooms or resizes the window,
within the map edges and zoom limits.

## Routes

Use the existing settings routes. Validate the optional boolean
`flutter_map_layout.wheel_zoom` in the core and its Python reference.

## UI

Fit on entry, column selection changes and Ctrl+0. Keep all selected columns
on narrow windows. Scroll with the wheel and drag the background to pan.
Zoom around the centre with Ctrl+wheel, the toolbar or the keyboard. In
Settings → Map, offer a switch that swaps the two wheel actions. Keep
scrolling available inside open helper cards. Preserve explicit benchmark
scales, including 100%. Update the eight manual sources.

## Acceptance

Check the whole 39-card view at 2×, live updates, changing height and width,
centred wheel and button zoom after pan, Fit and Ctrl+0, filter changes and
nested scrolling. Verify both wheel modes and persistence across restarts.
Allow Fit below 30% for tall maps. Keep the 200% zoom limit.
The separate high-zoom cache performance blocker in #40 remains open.
