# 105 Projects MCP server

Expose Maprisma's AI Project Center as a local stdio MCP server (`maprisma-core projects-mcp [--data-dir PATH]`) so coding agents and test harnesses can create, inspect, plan, review, run, pause, message, and delete projects over JSON-RPC 2.0.

## Invocation

```bash
# Against the default Maprisma store (~/.local/share/maprisma/ai-project-center):
maprisma-core projects-mcp

# Against an isolated store (e.g. for testing; disables systemd schedule timers):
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

- **Opt-in stdio only:** nothing starts `projects-mcp` automatically; it speaks JSON-RPC 2.0 over stdin/stdout (256 KiB max line length, strict ID and parameter validation).
- **Lazy store lock:** `initialize`, `ping`, and `tools/list` work even while a Maprisma window holds the store lock. On `tools/call`, if another process holds the exclusive `flock`, the tool returns `isError: true` with `code: "project_center_busy"` and stays alive until the lock is released (or use `--data-dir`).
- **Same safety boundary as the GUI:** every call routes through `CoreService.projectCenterCall` (`AiProjectCenterPlugin`), keeping Settings › Rules authorization, adapter validation, `--add-dir` symlink checks, approval digests, store/prompt caps, and process-group supervision.
- **Clean shutdown:** on stdin EOF, `service.close()` awaits `projectCenter.shutdown()` so any running agent trees stop cleanly and the store lock is released.
- **Isolated testing:** passing `--data-dir` sets `projectSchedules: false` so test stores never create or modify real systemd user timers.

## Tools (19)

`projects_profiles`, `projects_summary`, `projects_list`, `projects_get`, `projects_save`, `projects_move`, `projects_set_importance`, `projects_set_schedule`, `projects_delete`, `projects_review`, `projects_setup`, `projects_setup_apply`, `projects_plan`, `projects_run`, `projects_continue`, `projects_pause`, `projects_message`, `projects_message_drop`, `projects_wait`.

## Sister project

AI Agents Map ships the matching standalone stdio server `projects_mcp.py [--data-dir PATH]` with the same 18 non-schedule tools.
