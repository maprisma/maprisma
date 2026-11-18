# 074 Agent activity and local activity log

Author: Codex · Reviewer: Antigravity · Branch: task/074-agent-activity

## Goal

Show what each running agent is doing and what started it. Let users opt
into local history for agent and model activity and review or export it.

## Routes

Proposed wire contract. See the [plan](../plan-agent-activity.md) for nested
fields and applicability.

| Part | Route | Kind | Params | Result |
| --- | --- | --- | --- | --- |
| A | `agents.session_activity` | read | `command: string, instance: string` | Bounded session detail with status, latest request, answers, tool calls and edited files |
| B | `agents.progress` | read | `command: string, instance: string` | `{progress: Progress?}` |
| B | `map.snapshot` | read | Existing params | Add nullable progress and opaque instance ID to running instances |
| C | `agents.activity_report` | read | `command: string, instance?: string` | `{status, observed_at, instances[], report?}` |
| D | `settings.get`, `settings.update` | read/change | Existing update envelope with the three log settings | Extend settings response with validated defaults and stored values |
| D | `activity_log.report` | read | `from_day?: string, through_day?: string, cursor?: string` (inclusive ISO dates) | `{from_day, through_day, local_topics_available, entries[], next_cursor?, by_source[], by_project[], by_day[], by_week[]}` |

Instances use `{id, pid, label}`. An activity report contains
`{instance, details, progress, timeline[], helpers[], origin, phase, stuck}`.
Timeline groups use `{from, to, kind, files[]}`. A file observation is
`{path, at, attribution}` with attribution `verified` or `observed`. Helpers use
`{pid, label, elapsed_ms}`, and origin uses
`{ancestors[], terminal_title?, close_risk}`. Phase is `planning`,
`editing`, `testing`, `finished` or `unknown`. Stuck is nullable evidence
with elapsed idle time. History aggregation rows contain group key, span
count, elapsed total, token subtotals with unknown counts and cost groups
by currency and accounting kind. Wire times are UTC ISO 8601, except local
calendar keys. Missing, exited and ambiguous instances have explicit
statuses.

MCP tools are `report_progress(step, done, total, note?)` (B) and
`activity_log_report(from_day?, through_day?)` (D). Both use local stdio.
The report delegates to `activity_log.report`. The progress tool writes only
for the owning live instance.

## UI

Add “What is it doing?” to agent and instance menus. The live overlay shows
request, answers, tools, progress, changed-file timeline, helpers, origin,
phase and possible stuck state. It refreshes while open, copies the whole
report and closes with Esc. Show reported progress on map and follow.

Add “AI activity log”, “Keep log for”, and “Topic summaries by local LLM”
to Settings. The log and local summaries default off and retention defaults
to two days. History opens in the themed report overlay with copy, date
filter and export to text and JSON. Append UI keys in all eight languages
and add a manual chapter covering evidence, settings and exports.

## Acceptance

- Antigravity fixture database returns current work and edited files.
  Missing, incompatible and corrupt databases fall back without writes.
  Adapter metadata selects the reader form.
- Progress validates arguments, isolates concurrent instances and rejects
  PID reuse. Map and follow show the latest report.
- All known adapters can open the live overlay. Tests cover timeline
  grouping, excluded directories, phase and stuck evidence, ancestry and
  process-tree text, and multiple or exited instances. Live copy includes
  every section, refresh preserves scroll, and Esc stops refreshing.
- History is opt-in and works for supported agent and runtime observations.
  Tests cover sanitization, private JSONL writing, day-file pruning, usage
  accounting, local-summary fallback and day/week aggregation. Verify local
  CLI and MCP results and both export formats.
- Run branch checks, full suites and build as listed in the plan. Capture
  both dialogs in light and dark. Report commits, test counts, schema
  assumptions and unresolved questions.

External runtime coverage uses existing observations and displays unknown
values when attribution is unavailable.
