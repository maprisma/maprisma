# 105 Projects MCP server

Expose Maprisma's AI Project Center as a local stdio MCP server (`maprisma-core projects-mcp [--data-dir PATH]`) so coding agents and test harnesses can create, inspect, plan, review, run, pause, message, and delete projects over JSON-RPC 2.0.

## Invocation

```bash
# Against the default Maprisma store (~/.local/share/maprisma/ai-project-center):
maprisma-core projects-mcp

# Against an isolated store (e.g. for testing):
maprisma-core projects-mcp --data-dir /tmp/maprisma-test-data
```

Example MCP client entry (`.mcp.json` / `mcp_config.json`):

```json
{
  "mcpServers": {
    "maprisma-projects": {
      "command": "/usr/lib/maprisma/lib/maprisma-core",
      "args": ["projects-mcp"]
    }
  }
}
```

(When running from a source checkout, use `dart run packages/maprisma_core/bin/maprisma-core.dart projects-mcp --data-dir /tmp/maprisma-test-data`.)

## Behaviour and safety

- **Opt-in stdio only:** nothing starts `projects-mcp` automatically; it speaks JSON-RPC 2.0 over stdin/stdout (256 KiB max line length, strict ID and parameter validation, `additionalProperties: false` enforced on all tools).
- **Trust boundary:** any MCP client connected to `projects-mcp` can create, approve, and run projects under Settings › Rules without a GUI click; only configure this server for trusted coding agents or test harnesses.
- **Nested-run guard:** every agent launched by AI Project Center receives `MAPRISMA_PROJECT_MANAGED=1`; `projects-mcp` refuses all mutating and launch tools (`project_nested_mcp_refused`) if started inside a managed project run.
- **Lazy store lock:** `initialize`, `ping`, and `tools/list` work even while a Maprisma window holds the store lock. On `tools/call`, if another process holds the exclusive `flock`, the tool returns `isError: true` with `code: "project_center_busy"` and stays alive until the lock is released.
- **No background schedule side effects:** `projects-mcp` disables systemd timer reconciliation and schedule request polling (`projectSchedules: false`), so read-only MCP calls never launch due scheduled runs.
- **Non-blocking wait & clean shutdown:** `projects_wait` runs concurrently without blocking `ping`, `projects_pause`, `projects_message`, `notifications/cancelled`, or stdin EOF / `SIGINT` / `SIGTERM`; on EOF, waits cancel immediately and `service.close()` awaits `projectCenter.shutdown()`.

## Tools (19)

`projects_profiles`, `projects_summary`, `projects_list`, `projects_get`, `projects_save`, `projects_move`, `projects_set_importance`, `projects_set_schedule`, `projects_delete`, `projects_review`, `projects_setup`, `projects_setup_apply`, `projects_plan`, `projects_run`, `projects_continue`, `projects_pause`, `projects_message`, `projects_message_drop`, `projects_wait`.
