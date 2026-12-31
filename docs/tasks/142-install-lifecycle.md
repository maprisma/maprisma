# 142 · Verify fresh installation, repair and update destinations

## Goal

Verify what happens to missing programs, existing installations in default or
shared folders and programs installed outside Maprisma. Make the review
identify the target before allowing changes. Keep user data intact.

## Routes and UI

Use agents.details and agents.action_preview to expose repair and update
choices. Add an explicit maintenance mode to installers.preview for existing
Linux providers. Show the planned change, or guidance when the original
installer must be used. Keep the first-install folder picker separate.

## Acceptance

- Exercise discovery and maintenance using private fixtures. Never apply
  maintenance to the developer's installations or run a model.
- Reject stale cached update commands or an unexpected installation owner.
- Keep shared installations in the selected folder and preserve settings,
  models and user service preferences. Require review before a change.
- Verify the relevant widgets, action permissions, contracts and translations.
