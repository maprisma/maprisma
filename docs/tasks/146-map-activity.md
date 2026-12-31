# 146 · Keep working agents visible

## Goal

Keep activity visible when working in another window. Recognize long Codex turns even when substantial tool output follows the start event.

## Routes and UI

Keep the existing protocol. Default to background scans on the visible map. Share the light clock between agent pulses and the existing provider and model lights. Respect explicit pause, manual scans, lights off and reduced motion. Update the manual in all languages.

## Acceptance

- Exercise both open session files and recent sessions, long output, completion, cancellation and staleness.
- Verify that focus changes preserve the default, that a working agent can pulse without a visible line, and that idle agents stop.
- Verify the rebuilt preview with disposable session events and both provider and model connections.
