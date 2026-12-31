# 145 · Agent installation previews on CachyOS

## Goal

Offer a Pacman install command only when the agent package is available
in the configured repositories. The Plasma preview offered a privileged
Hermes installation even though the local sync databases lacked the package.

## Routes and UI

Keep the existing protocol. Check Linux agent install recipes during preview
and revalidation. Show the adapter's manual instructions or homepage when
automatic installation is unavailable. Reuse the translated installer text.

## Acceptance

- Query only the local package index, without refreshing it or installing
  anything. Keep the desktop helper first and preserve removal and maintenance.
- Cover package availability, missing packages and stale approvals in tests.
  Recheck Hermes and OpenClaw in the isolated CachyOS preview.
