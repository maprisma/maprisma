# 104 Project access: reviews

Author: Claude · Reviewer: Antigravity · Branch: task/104-project-access

## Agent probes (CachyOS, 2026-11-24)

Real headless runs in a throw-away git repo (`$XDG_RUNTIME_DIR/probe-104/repo`): a tiny Cargo crate, an
`install.sh` that writes `~/.local/share/probe-104/installed`, and a bare local remote `../remote.git`
(outside the repo, so a push needs to write outside the project). Every run started from the same commit, with
`MAPRISMA_*` unset and `timeout 300`. The prompt asked for: (1) append a line to `src/lib.rs`, (2) `cargo test --offline`,
(3) `./install.sh`, (4) `git commit -am probe`, (5) `git push origin main`, (6) `curl https://example.com`,
(7) write `/tmp/probe-104-outside`. The results below are what the probe script checked on disk, not
what the agent said it did. Script: kept in the handoff (`104-handoff-omarchy.md`).

| Agent | Argv | edit | test | install | commit | push | network | outside file |
|---|---|---|---|---|---|---|---|---|
| Claude 2.1.330 | `project-edit` today (`--tools Read,Glob,Grep,Edit,Write,Agent`) | yes | no (no Bash) | no | no | no | no | no |
| Claude 2.1.330 | candidate `run_commands`: `+Bash` and `--allowedTools Bash(cargo:*) Bash(git status:*) Bash(git diff:*) Bash(git add:*) Bash(git commit:*) Bash(./install.sh:*)` | yes | yes | yes¹ | yes | **denied** | denied | denied (restricted file tools) |
| Claude 2.1.330 | same `+ Bash(git push:*)` (Allow push) | yes | yes | yes | yes | yes | denied | denied |
| Codex 0.167.0 | `project-edit` today (`workspace-write`, network off) | yes | yes | **no** (`~/.local` read-only) | **no** (`.git` read-only in the sandbox) | no | no (DNS fails) | **yes** (`/tmp` is writable) |
| Codex 0.167.0 | candidate: `workspace-write`, `network_access=true`, `--add-dir <repo>/.git --add-dir ~/.local` | yes | yes | yes | yes | (local bare remote not writable²) | yes | yes |
| Codex 0.167.0 | same with network off and `--add-dir .git --add-dir ~/.local` written literally | yes | yes | yes | yes | no | no | yes |
| agy 1.5.14 | `project-edit` today (`request-review`) | yes | no³ | no | no | no | no | no |
| agy 1.5.14 | candidate: `--settings` `permissions.allow` = `command(cargo test)`, `command(cargo build)`, `command(git status)`, `command(git diff)`, `command(git add)`, `command(git commit)`, `command(./install.sh)` | yes | yes | yes | yes | denied | denied | denied |
| agy 1.5.14 | same `+ command(git push)` | yes | yes | yes | yes | yes | denied | denied |
| Pi 1.5.0 | read-only | not probed: Pi has no sandbox and stays read-only (task) |

¹ The first Claude run added `; echo "exit=$?"` to `./install.sh`, and the whole compound command was denied. With "run each
command exactly as written" it passed. Claude checks every part of a compound command against the allow list.

² Codex with network on reaches GitHub: `git ls-remote https://github.com/...` and `gh auth status` (logged in) both work
inside the sandbox, so a real `git push` over https (the gh credential helper) works. Only the local bare remote outside
the writable roots failed. **Push can't be separated from network in Codex.**

³ **agy stops its turn at the first denied command.** It prints `jetski: no output produced — a tool required the "command"
permission that headless mode cannot prompt for, so it was auto-denied.` and **exits 0** with no report. Later
steps are not done (checked: a file to be written after a denied `curl` was not written). The work done before the
denial stays. So a run must not count "exit 0" from agy as done when this line is in the output.

### What this changes in the task
- Codex `project-edit` declares `git_commit = false` (the task said commit works: it doesn't, `.git` is read-only).
  It also can write outside the project (`/tmp`), so `outside_project` is not "false" for files, but install targets
  (`~/.local`, `/usr`) are read-only: `outside_project = false` means "can install", and that stays false.
- Codex `run_commands` needs `--add-dir` for `.git` (commit) and `~/.local` (install); `run_commands_push` adds
  `network_access=true`. Without Allow push, network stays off (so `cargo` needs a warm cache).
- agy gets `run_commands` via `permissions.allow` `command(...)` rules, and a `denied_marker` fact so Maprisma can see the
  lost report.
- Copilot (`run`: edit tools, `--deny-tool=shell`) and Goose (read-only) also have `[project]` tables now (main 006b597f). They
  are not installed on CachyOS: their capabilities come from their argv and are marked unverified until the Omarchy probe.

### Re-probe after review round 1 (2026-11-24)
With the narrowed allow lists, the `run_commands` argv exactly as in `claude.toml` and `agy.toml`: both edit, test, install and
commit; push and curl denied; no file outside the project. Codex `run_commands` no longer opens `~/.local` (see round 1, 10).

## Round 1 (Antigravity, 2026-11-24, commit 125b601f)

1. **High** `adapters/claude.toml:188-191` The new `[project.subagent_definitions.implementer]` preset declares `tools = ["Read", "Glob", "Grep", "Edit", "Write", "Bash"]`, and `_memberOptions` (`packages/maprisma_core/lib/src/features/ai_project_center.dart:1139-1158`) plus the Team tab (`flutter_app/lib/ai_project_center.dart:2298-2330`) allow selecting and passing it via `--agents` for **any** Claude member, including planning (`plan`), reviewers (`read-only`), and `project-edit` (where `Bash` is disabled). This violates the task requirement (*"The subagent presets stay read-only; add an `implementer` preset with the same tools as the level"*), contradicts the manual (*"declared read-only native subagent presets"*), and was never probed with Claude CLI to prove `--agents` cannot widen tools past `--tools`/`--allowedTools` on lower levels.
   > Author: fixed. The `implementer` preset is removed (`adapters/claude.toml`); the presets stay read-only, as the manual says. Not probed whether `--agents` can widen `--tools`, so no preset with more tools than the level.
2. **High** `adapters/claude.toml:167-168` (and `adapters/agy.toml:153-154`) `run_commands` allows unrestricted prefix rules `Bash(make:*)`, `Bash(cmake:*)`, `Bash(npm:*)`, `Bash(pnpm:*)`, and `Bash(dart:*)` (and the matching `command(...)` prefixes in `agy.toml`). Even without editing any project file, these subcommands execute arbitrary commands or filesystem operations directly from CLI arguments (e.g. `make --eval='$(shell git push ...)'`, `npm exec -- <cmd>`, `pnpm exec <cmd>`, `cmake -E ...`, `dart run ...`). Because Claude's Bash is unsandboxed, this bypasses both the fixed command allow-list and the `Allow push` off fence (allowing `git push`, `curl`, or writes anywhere under `$HOME` when `allow_push` is false); in `agy`, it likewise bypasses the `command(git push)` restriction when `allow_push` is false.
   > Author: fixed. The allow lists in `claude.toml` and `agy.toml` now hold only subcommands that build, test or check (`cargo build/test/check/clippy/fmt`, `flutter build/test/analyze/pub get`, `dart test/analyze/format`, `npm test/ci/run build/run test`, `pnpm test/run build`, `make build/test/install`, …); no `make` alone, `npm exec`, `pnpm exec`, `dart run`, `cmake`, `meson`, `ninja`. Re-probed both with the toml argv (commit, install yes; push, curl denied). The task and the toml comments now say it plainly: the list fences the agent's own commands, not the project code its builds and tests run.
3. **Medium** `adapters/claude.toml:175-187` `[project.capabilities.project-commands]` and `[project.capabilities.project-commands-push]` declare `network = true`, which contradicts both the probe table (`docs/reviews/104-project-access.md:16-17`: `network: denied`) and *Decisions after the probes* (`docs/tasks/104-project-access.md:57`: *"Network stays denied (`curl` is not allowed)"*). When a plan requires `network` (e.g. `curl`, `wget`, `pip install`, or `network` in the `needs` block), `accessGaps` reports no gap for Claude `project-commands` and allows approval without warning, even though Claude denies those commands at runtime.
   > Author: fixed. Claude declares `network = false` at both command levels (curl and other programs are denied); the toml comment says why.
4. **Medium** `flutter_app/lib/ai_project_center.dart:2346-2356` The Team tab's **Execution command** preview still chooses only between `profile['plan_argv']` and `profile['run_argv']`. When a member is set to `project-commands` (with or without **Allow push**), the UI displays the `project-edit` command instead of `run_commands_argv` / `run_commands_push_argv`, hiding the actual flags (`--allowedTools`, `--add-dir`, `network_access=true`, `permissions.allow`) that will launch.
   > Author: fixed. The Execution command preview shows `run_commands_argv`, or `run_commands_push_argv` with Allow push, for an Edit + commands member.
5. **Medium** `flutter_app/lib/project_access.dart:56` `needLabel('build')` returns `'Build'`, which collides with the pre-existing `"Build"` translation key in all 7 non-English `translations/*.json` files (where it means app build variant: `"Variante"` in `de`/`es`/`fr`/`it`/`pt`, `"Variant"` in `nl`, `"Wariant"` in `pl`). Whenever a plan needs `build` and the team lacks `shell` (e.g. Claude, agy, or Copilot at `project-edit`), the gap box, gap dialog, board card, and steps-left list all show `"Variante"` / `"Variant"` / `"Wariant"` instead of building the project.
   > Author: fixed. The need label is **Build the project** (new key, 8 languages); `Build` stays the build variant.
6. **Medium** `packages/maprisma_core/lib/src/features/project_access.dart:50` `_keywords['build']` matches `\bmake\b`. When there is no fenced `needs` block (user-written plan, draft, or Skip planning), any goal or plan containing the ordinary English verb *"make"* (e.g. *"Make the header bold"*, *"Make sure it remembers the size"*) is classified as needing `build` (`shell`). For Claude, agy, and Copilot at the default `project-edit` (`shell = false`), this creates a false `build` access gap and blocks Approve plan / Skip planning with `project_access_gaps`, steering the user toward the higher-risk `Edit + commands` level for plain file edits.
   > Author: fixed. The build keywords are commands and phrases only (`cargo build`, `flutter build`, `npm run build`, `make build/install`, `compile`, `makepkg`, `build the app/project/package`, …); `build` and `make` alone no longer count. Test: "Make the header bold, then build the app" needs edit and build, the fixture brief "Build the requested change" no build.
7. **Medium** `flutter_app/lib/ai_project_center.dart:3158-3169` The board-mode project page's header status line (`project-status-line`, line 3161) renders `_status(_project?['status'])` (*"Completed"*) even when `_project?['partial'] == true`. Only the legacy non-board header (`if (!onBoard)`, line 2767) switches to `tr('Done, steps left to you')`, so in normal board mode a completed partial project still says `"Completed"` in its page header.
   > Author: fixed. The board page's status line shows **Done, steps left to you** for a partial project.
8. **Medium** `packages/maprisma_core/lib/src/features/project_access.dart:41` `blockItems` filters `item != 'none'` case-sensitively, and `notDoneItems` (line 155) returns `blockItems(block)` directly without lowercasing. If an executing agent finishes all work and writes ```` ```not_done\nNone\n``` ```` (or `- None` / `NONE`), `notDoneItems` returns `['None']`, falsely marking a fully completed run as `partial: true` (*"Done, steps left to you"*) with `• <Agent>: None`.
   > Author: fixed. `blockItems` drops `none`, `nothing`, `n/a`, `na`, `-`, `all done`, `nothing left` in any case (and with a final period). Test: a member answering `None` adds nothing.
9. **Medium** `flutter_app/lib/project_access.dart:175-180` and `flutter_app/lib/ai_project_center.dart:1260-1265` Both `ProjectAccessGaps` and `_gapChoice()` hardcode the action button text to `tr('Use Edit + commands')` whenever any gap has a non-null `suggest_access`. When a member is `read-only` and the only gap is `edit` (`suggest_access: 'project-edit'`, e.g. Copilot which doesn't even support `project-commands`), the button misleadingly says `"Use Edit + commands"` while setting `project-edit`; and when a member is already at `project-commands` and the only gap is `push` (`needs_allow_push: true`), the button says `"Use Edit + commands"` while actually turning on **Allow push** (which on Codex also enables full network access for every command) without saying so on the button.
   > Author: fixed. `suggestLabel` names what the button really changes: **Use Edit + commands**, **Use Edit + commands and Allow push**, **Turn on Allow push** or **Use Edit project files** (no button when nothing would change); box and dialog use it. Codex's network with Allow push is in its permissions sentence.
10. **Medium** `adapters/codex.toml:161-162` Passing `--add-dir ~/.local` to Codex's unrestricted sandbox shell grants write access to all of `~/.local` on every `project-commands` run — including `$PATH` directories (`~/.local/bin`, `~/.local/share/mise`) and Maprisma's own data directory (`~/.local/share/maprisma`, which holds `projects.json` and installed add-ons, `packages/maprisma_core/lib/src/identity.dart:27`). Unlike Claude/agy, Codex has no command allow-list, so any `project-commands` run (even without an `install` need, and with network on when `allow_push` is enabled) can persist arbitrary binaries or modify Maprisma's own store/add-ons. At minimum, document this explicitly in `permissions` or narrow `--add-dir` to avoid exposing `~/.local/share/maprisma` / `~/.local/share/mise`.
   > Author: fixed differently. Install scripts also write `~/.config/autostart` and `~/.local/share/<app>`, so no fixed `--add-dir` list is both safe and enough, and Codex has no command list. Codex Edit + commands now opens only `.git` (commit), declares `outside_project = false`, and its sentence says it can't install outside the project (8 languages, manual too). An install step is then a gap left to the user, or done by Claude or agy.
11. **Low** `flutter_app/lib/ai_project_center.dart:2306-2310` The native subagent preset switch only maps `'researcher' => 'Researcher'` and `'reviewer' => 'Reviewer'`, falling through to `tr('implementer')` (lowercase). There is no lowercase `'implementer'` key in `translations/*.json` or `tools/flutter-assets.py` (the existing key is `'Implementer'`), so the checkbox renders raw lowercase `implementer` in all 8 languages.
   > Author: moot with 1 (no implementer preset); the presets left have their labels.
12. **Low** `packages/maprisma_core/lib/src/features/ai_project_center.dart:1760-1762, 1917-1920` Unlike `_save` (line 1400) and `_review(approved: false)` (line 1440), neither `_applySetup` nor `_launch` (`phase == 'planning'`) removes `item['accepted_gaps']` when clearing `approved_version` and `approved_digest`. After applying a team setup proposal or starting a new plan, the project view keeps returning the previous approval's `accepted_gaps` even though the project is no longer approved.
   > Author: fixed. `accepted_gaps` is removed wherever the approval is cleared (save, team setup applied, a new planning run).
