# 104 Project access: an "Edit + commands" level, and no approval of steps the team can't do

> **Status 2026-11-23: open.** Written from Uwe's "test" project run (id d2f51572…): the brief said
> "save the new window size and position … then install, commit and push this apps". The plan listed
> test, install, commit and push. It was approved and ran with `project-edit`, and Claude ended with a
> "Still to do, from a session with a shell" list. The code was edited, but nothing was built, tested,
> installed, committed or pushed.

Author: Claude · Reviewer: Antigravity · Branch: task/104-project-access

## Problem (checked 2026-11-23 against main 221643b9)

**Gap 1: no access level that can run commands.** Only `read-only` and `project-edit` exist
(`ai_project_center.dart:360`), and what `project-edit` allows differs from agent to agent. Only these 4
adapters have a `[project]` table. The other 13 (`bionic`, `copilot`, `crush`, `cursor-agent`, `dsh`,
`gemini`, `goose`, `grok`, `hermes`, `muse`, `omp`, `openclaw`, `opencode`) have none,
so they are refused with `project_agent_unavailable`.

| Agent (CLI checked) | `project-edit` run today | Shell | Can it test / install / commit / push? |
|---|---|---|---|
| Claude 2.1.330 | `--tools Read,Glob,Grep,Edit,Write,Agent`, `acceptEdits`, prompts `none` | **no** (Bash not in `--tools`) | none of them; its subagent presets have only Read/Glob/Grep |
| Codex 0.167.0 | `exec --sandbox workspace-write`, approval `never`, network off | yes, inside the project folder | `cargo test` only with a warm cache (no network); `./install.sh` fails outside the workspace (`~/.local`, `/usr`); `git commit` works; **`git push` fails** (no network) |
| agy 1.5.14 | `--mode accept-edits --sandbox`, `toolPermission: request-review`, approvals denied | terminal limited by the sandbox, and every command that needs review is **denied** | mostly no; nothing tells the plan which ones pass |
| Pi 1.5.0 | `access_modes = ["read-only"]`, tools `read,grep,find,ls` | no | none (on purpose: Pi has no sandbox) |

So the same team row "lead · project-edit" means three different things, and none of them can do
the whole "build, install, commit, push" job a brief often asks for.

**Gap 2: approval doesn't check what the plan needs.** The planner had read-only tools only, and wrote
the plan in plain text ("I wasn't able to … call ExitPlanMode"). Its steps 4–7 asked for `cargo test`,
`./install.sh`, `git commit` and `git push`. Approval bound the team and digest but never compared the
plan's steps with what the chosen access allows. The run then "ended successfully" (exit 0), and the
board showed the project as **completed**.

## Goal
1. A team member can be given a third level, **Edit + commands**. In that level the agent edits files and
   runs commands in the project folder: build, test, install, commit, and push only if the user turns
   it on. It is shown as the higher-risk level, and each agent declares honestly what it can do in it.
2. Before approval Maprisma says which planned steps the team can't do with its access, and offers the
   level that can (or marks them as "left to you"). A run that leaves steps undone is not shown as
   simply "completed".

## Core
- **Access model.** `access` ∈ `read-only | project-edit | project-commands`. Each adapter's `[project]`
  declares one argv per level (`plan`, `run`, new `run_commands`) and a `capabilities` table per level:
  `edit`, `shell`, `network`, `outside_project` (install into `~/.local`, `/usr` via `pkexec`), `git_commit`,
  `git_push`. `access_modes` lists only the levels an adapter really supports. Missing facts mean `false`;
  nothing is assumed from CLI flags alone (as in task 082).
- **Claude `run_commands`:** `--permission-mode acceptEdits --permission-prompts none --tools
  Read,Glob,Grep,Edit,Write,Agent,Bash` plus `--allowedTools` for `Bash(cargo:*)`, `Bash(git status:*)`,
  `Bash(git diff:*)`, `Bash(git add:*)`, `Bash(git commit:*)`, `Bash(./install.sh:*)`, `Bash(pgrep:*)`, and
  the project's build tools (flutter, npm, make, python -m unittest, tools/test-changed …). `git push` is added
  only when the project's **Allow push** switch is on. Anything else is denied (prompts `none`), not asked.
  The subagent presets stay read-only; add an `implementer` preset with the same tools as the level.
  Check every flag against `claude --help` of the installed version and note the version in the toml.
- **Codex `run_commands`:** `workspace-write` with `sandbox_workspace_write.network_access=true` only
  when push or package downloads are allowed; `--add-dir` for the install target only when the plan's
  install step is approved. `project-edit` stays as today but declares `shell = true, network = false`, so
  Gap 2 can tell the user that push will fail.
- **agy `run_commands`:** only if agy 1.5.x can allow named commands without review in print mode.
  Otherwise agy does not declare the level, and its `project-edit` declares `shell = false` (requests
  needing review are denied). Verify with a real headless run, not the help text.
- **Pi:** stays `read-only` (no sandbox). Its toml says why.
- **Other adapters:** none gets a `[project]` table in this task. The task records one line per adapter
  (which flags would be needed) in `docs/adapter-format.md` so a later task can add them.
- **Plan needs.** The planning prompt asks for a fenced `needs` list at the end of the plan
  (`edit | build | test | install | commit | push | network`). The planner is told it has no
  ExitPlanMode tool and is to answer in text, so it no longer starts with an apology. `needs` is parsed
  when the plan is saved (missing list → derived from keywords in the brief and plan:
  install/commit/push/test/build/cargo/flutter/git/npm, with a lower-confidence flag).
- **Approval check.** New result field `access_gaps`: for each need not covered by any executing member's
  capabilities, `{need, members, suggest_access}`. Approval with gaps needs an explicit
  `accept_gaps: true` (bound into the digest); otherwise `project_access_gaps`.
- **Result state.** When the run ends with gaps that were accepted, or the agent's output lists steps it
  couldn't do (marker in the run prompt: a fenced `not_done` list), the project ends as
  `completed_partial` with those steps, not `completed`.

## Routes
- Project save/approve: `team[].access` accepts `project-commands`; new param `allow_push` (bool,
  default false); approve gains `accept_gaps`.
- Project state result: `needs`, `access_gaps`, `not_done`, status value `completed_partial`.
- Agent profile result: `capabilities` per access mode.
First `routes.json` (`"source": "manual"`), then `tools/protocol.py doc` + `client`, `"protocol"` raised.

## UI
- Team row access menu: **Read only · Edit files · Edit + commands**. Each choice shows the agent's
  declared capabilities as a short line (e.g. Codex "Edit files": "runs commands in the project, no
  network: push will fail"). A level an agent doesn't declare is not offered.
- Project settings: **Allow push** switch (off by default; risk colour as in the permission lists).
- Approval card: an amber box "This team can't: install, push" with **Use Edit + commands** (changes the
  member's level and refreshes the gaps) and **Leave these to me** (approves with `accept_gaps`).
- Board card and project page: `completed_partial` shows "Done, steps left to you" with the list
  (status levels: amber, not red).
- All texts in the 8 languages; manual chapter "Projects › Team" updated with the three levels and
  what each agent can do (table as above, short).

## Acceptance
- Claude `project-commands` runs `cargo test` and `git commit` in a temp repo, and `git push` is denied
  unless Allow push is on. A real headless run with the installed CLI, its version noted in the review.
- Codex `project-edit` declares no network; a plan with `push` shows the gap before approval.
- agy declares only what a real headless run proved.
- Pi still offers only Read only.
- Approving the "test" project's plan (brief + plan text as a fixture) with `project-edit` is refused with
  `project_access_gaps` listing test, install, commit, push. With `accept_gaps` it runs and ends
  `completed_partial` with those steps.
- The planner prompt no longer makes Claude say it can't call ExitPlanMode (fixture run).
- Old projects with `project-edit` load unchanged; no global agent settings are written.
- Tests: core unit tests for capabilities, needs parsing, gaps, digest and partial state; protocol test;
  GUI widget tests for the access menu, gap box and partial card; `tools/test-changed` green per commit.
