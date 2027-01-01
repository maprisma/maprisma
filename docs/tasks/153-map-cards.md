# 153 Map inspection, sorting and viewport

Branch `win/map-cards`, based on `win/discover-followup`.

## Goal
Explain a selected server or skill without running it. Make connected items
easy to find while keeping manual order and zoom predictable.

## Routes
Extend details.mcp with variant-specific, cached information and details.skills
with individual file summaries. Keep access changes on connections.preview.
Save priority_columns in flutter_map_layout.

## UI
See [design notes](../plan-map-cards.md). More opens the existing access
preview directly. Close zoom uses known graph connections. See the updated
manual and seven translations alongside English.

## Acceptance
Verify distinct actions for both types and narrow and wide layouts. Cover
duplicate skill names, links, cache identity, exact access targets, saved
ordering, priority filter interactions, hover and keyboard controls, zoom
round trips, resized columns and centered bounds.
