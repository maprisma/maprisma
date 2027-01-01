# 157 Keep high-zoom AI Map animations responsive

Branch `win/map-resize` from `73ebe0c0`.

## Goal

Avoid redrawing all visible cards on every animation frame when the window
grows past the old 8,388,608 pixel snapshot limit.

## Routes

None.

## UI

Keep the visible crop at native resolution through 4096 × 2304 pixels.
For larger views, reduce only the settled snapshot resolution to stay within
one 36 MiB RGBA8 texture and 8192 pixels per side. Keep the live map at its
normal resolution and preserve hit testing, camera behaviour and updates.
Rebuild all eight Help PDFs from the navigation changes in task 156.

## Acceptance

- Exercise both sides of the old cutoff at 125% and 200%, fractional texture
  sizes, the new budget, extremely wide views and returning to native scale.
- Compare the second ten-second samples of the 39-card fixture with hover and
  mixed updates on Xvfb at 2× with six software raster threads. Check the
  3200 × 2732 and 3200 × 2734 boundary, 3200 × 2800, 3840 × 2160 and a
  size beyond the new budget. Recheck accelerated rendering and navigation.
- Verify the Linux suites and bundle, then repeat native Windows checks.
