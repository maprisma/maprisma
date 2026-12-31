# 127 Choose an installation folder

Author Codex · Branch `task/127-install-folders`

## Goal
Install supported local programs on a mounted data drive while keeping existing defaults.

## Routes
`installers.preview` and `agents.action_preview` accept an optional parent directory. Apply continues to use the reviewed handle.

## UI
Offer the system folder chooser in supported first-install reviews. Review the resolved destination and commands again before applying. Document the Linux choices in the manual.

## Acceptance
Check unchanged defaults, unsafe and occupied paths, folder changes, cancellation, build changes, agent commands and fixed destinations. Verify changes in core and widget tests.
