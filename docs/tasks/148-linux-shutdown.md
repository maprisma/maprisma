# 148 · Close the Linux map while frames are still rendering

## Goal

Prevent the intermittent GTK renderer abort reported on Plasma and reproduced on Omarchy Hyprland with the task 147 preview.

## Routes and UI

No protocol or visible UI changes. Preserve shutdown confirmation, project cleanup, popup hiding and Windows tray behavior.

## Acceptance

- Close the isolated Linux preview in tiled and maximized states, on native Wayland and XWayland. Check process exit status, including repeated launches.
- Verify that cancelling or refusing cleanup keeps rendering available. Prepare the renderer only after backend shutdown and bound the wait if rendering fails.
- Keep native CachyOS verification separate. Do not start model tests or touch saved presets.
