# 155 Migrate desktop Material widgets

Branch `task/155-material-ui` from `f5b95cbc`.

## Goal

Restore a clean Flutter analyzer run on Flutter 3.50.4 while keeping the desktop app and shared UI kit on the same Material types.

## Routes

None.

## UI

Use `material_ui` for widgets, themes, localization delegates and tests. Keep all eight locales, skin extensions, window opacity, shortcuts and terminal interactions. No text or workflow changes.

## Acceptance

- Analyze with the existing rules. Compare against the 167 deprecated imports and one deprecated localization delegate on the base.
- Resolve both kit packages from the same candidate using a temporary Git mirror and an isolated pub cache. Verify skins, terminal tabs, Discover and context review.
- Run the complete desktop checks, Linux preview and bundle inspection. Repeat native Windows checks with the matching kit before integration.
