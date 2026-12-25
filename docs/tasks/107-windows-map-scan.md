# 107 Windows inventory scan after first-run discovery

## Goal
Show enabled agents on the Windows map after adding detected agents.

## Routes and UI
Keep the existing map.snapshot polling protocol and map view.

## Acceptance
A Windows scan with two installed fixture agents and an activity timestamp
returns both agent nodes. A packaged Windows scan of the same enabled
add-ons as the affected installation completes with a populated graph.
Do not attempt Linux systemd configuration or POSIX-only MCP cache writes.
