# 125 Launch Pi from the desktop

## Goal
Use installed terminal agents, including Pi, when the Linux desktop finds a mise shim first or lacks the user’s configured program directory.

## Routes and UI
No protocol or UI changes. Both terminal modes use the same session launcher.

## Acceptance
Verify a real launch with a failing shim, a custom environment.d directory, a mise-only install and a direct executable. Preserve Windows behavior and direct executable precedence for all agents. Do not change mise settings or run discovery probes.
