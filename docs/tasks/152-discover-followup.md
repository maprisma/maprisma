# 152 Discover search and skill validation

Branch `win/discover-followup` · [Handoff 38](https://github.com/uBruckhaus/maprisma-dev-monitor/issues/38)

## Goal
Keep local recommendations relevant in each language. Stop a download when two folders match the requested skill. Check each file against the selected Git revision before staging.

## Routes
No contract changes. The existing `skills.web_fetch` validation now rejects ambiguous folder matches, negative file sizes and mismatches between reported and downloaded byte counts. The Python reference uses the same checks.

## UI
Match word prefixes in recommendations so German “Rechnungen” excludes “Umrechnungen”. Preserve substring search for saved items and paths, saved results first, and directory ranking for online results. Keep skills from separate repositories selectable even if they share a slug.

## Acceptance
- Use the eight shipped translations in Discover widget tests with no saved data. Check partial search and saved ordering separately.
- Exercise Escape from details to results and then to the map at 600 × 820 and desktop width.
- Reject ambiguous paths of equal and unequal length in either order before fetching contents. Preserve the single-skill repository fallback.
- Exercise empty files, individual and total size limits, mismatches and a bad second file with offline Dart and Python fixtures. A failed download leaves no files staged.
