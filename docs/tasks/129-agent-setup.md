# 129 Diagnose and tune an agent's local setup

## Goal
Follow a local agent connection from the map to the model server, show how much context the agent can use, and keep the effects of shared settings visible. Start with Pi and Hermes. Keep existing provider-level settings, review and Undo available.

## Routes
- `models.setup(key, agent?)` starts a read-only task. Resolve the current bindings in the worker, including other agents connected to the provider. Distinguish missing facts from measured results.
- `models.monitor(key)` reads available hardware sensors and a bounded record of the latest measurement, including interruptions. The Linux tuning guard continues to serialize tests and enforce cutoffs.
- Configuration and measurement profiles also support coding and quiet operation.

## UI
Expose diagnosis and tuning directly on agent and provider menus and local connection lines. Choose the connection if ambiguous. Preserve provider drafts when opening an agent's settings. Show the selected agent and model, connected agents, context limits, model availability and hardware readings. A diagnostic request never starts generation. Keep the existing review and undo flow for changes.

## Acceptance
- Test connected, unconnected, shared and unavailable models, unknown sensors and interrupted measurements. No credentials in protocol results.
- Exercise narrow layouts, profile selection, model preselection and right-click without disturbing the primary connection gestures.
- Check clean agent installation paths in isolation, record actual setup outcomes and run one local inference workload at a time. Preserve live settings and installation locations. Hand off native Windows validation separately.

## Expanded installation checks

Exercise each catalog entry with a fresh user profile. Check version, launch and discovery after restart. Verify local connections where the adapter supports them and report separate limits for login or manual setup. Remove and reinstall Pi with its settings preserved. Confirm shared mise installations remain visible and usable without activation, including tools with no shim. A bootstrap package alone must not count as a working CLI. Use provider identifiers to resolve Codex model selections even when display names coincide.
