# 104 Handoff: finish task 104 on Omarchy

Written 2026-11-24 on CachyOS (replaces the handoff of 2026-11-23; its agent table is kept at the end). Task:
`docs/tasks/104-project-access.md` (read **Decisions after the probes** first: it changes parts of the plan below
it). Branch `task/104-project-access` in the worktree `/mnt/Data/Projects/maprisma-claude`, rebased on main 006b597f.
`/mnt/Data` is the same disk on both systems, so start in that worktree (the branch is checked out there), then
`git log --oneline main..` for what is done.

## Done on CachyOS (2026-11-24)
- **Probes** of the agents installed on CachyOS with real headless runs: claude 2.1.330, codex 0.167.0, agy 1.5.14
  (Pi stays read-only, not probed). Table and findings: `docs/reviews/104-project-access.md`, "Agent probes
  (CachyOS)". Script: `docs/tasks/104-probe.sh` (`--setup`, then one call per argv, `--clean` at the end).
  What the task had wrong: Codex's Edit files **can't commit** (`.git` is read-only in `workspace-write`); agy **can**
  run named commands in print mode (`permissions.allow` `command(...)`, prefix rules), but it ends its turn at the
  first denied command with exit 0 and no report (now `denied_marker`).
- **protocol:** two commits (the `features.call` note in `routes.json`, `docs/protocol.md`, client regenerated).
- **core:** `[project]` keys `run_commands`, `run_commands_push`, `capabilities.<level>`, `denied_marker` (validated in
  `adapter_data.py` and `adapters.dart`, assets regenerated); profiles for claude, codex, agy (Edit + commands and its
  push variant), copilot (Edit files: edit only, taken from its argv), pi and goose (read-only, with the reason);
  `projectCapabilities` in `feature_routes.dart`; `features/project_access.dart` (needs, gaps, not_done parsing);
  in the project center `_argvKey`/`_level`, `allow_push`, `needs`/`access_gaps`/`accepted_gaps`/`not_done`/`partial`
  in views and cards, `review` with `accept_gaps` (`project_access_gaps`), the digest (old approvals stay valid),
  planner and execution prompts, store checks; capability `access`. Tests: `ai_project_center_test.dart` (group
  "task 104"), `feature_plugins_test.dart`.
- **gui:** `flutter_app/lib/project_access.dart` (labels, default level, gap box, steps-left box); the access menu with
  three levels, a capability line and a risk note; **Allow push** switch (Team tab, execution); the gap dialog on
  **Approve plan** and **Skip planning** (**Use Edit + commands** / **Leave these to me**); "Done, steps left to you"
  in the page header and on board cards; the shield hint knows the new level. A new member starts with Edit project
  files, never Edit + commands. Strings in all 8 languages (`translations/*.json`, keys in `tools/flutter-assets.py`);
  two manual paragraphs after the shield paragraph in all 8 `docs/manual/manual*.html`. Tests:
  `flutter_app/test/project_access_test.dart`.
- **Review:** round 1 by Antigravity (12 findings, all fixed; see `docs/reviews/104-project-access.md`); round 2 (3 findings, all fixed); round 3 **CLEAN**
  (commit a91dd663). The Omarchy changes got round 4, **CLEAN** at 5e33bbad (below).

## Checks run on CachyOS (a91dd663 + docs)
`tools/test-changed --base main` (complete suites): Dart core and `flutter-dev check` green; Python suite: only the 7 known
environment failures of this machine (4 parity FAILs: system_actions, addons, system_moves, setup_guide; 3 ERRORs:
model_files, installers, model_removals), the same on main 006b597f when run beside `maprisma-addons`;
`UV_OFFLINE=1 tools/typecheck.sh` 0 errors.

## Done on Omarchy (2026-11-24)
Steps 1 (re-probes), 2 (Copilot, the one-line notes in `docs/adapter-format.md`) and 5 (review **Round 4 CLEAN** at
5e33bbad by Antigravity + Codex 0.171.0), the complete checks and the preview build are done:
- **Dart core:** format + analyze 0 issues; all task 104 core tests (`ai_project_center_test.dart`) pass; 69/69
  `tools/diff-core.py` cases pass; the AOT release transport check passes. 16 unrelated tests fail on this host
  (usage_refresh, activity_stdio, agent_detect, dictation, feature_plugins): Omarchy exports `XDG_CACHE_HOME` and
  runs live collectors/backends.
- **Flutter:** format + analyze 0 issues; 799/799 widget tests pass.
- **Python:** `python3 -m unittest discover -s tests -q` 1437/1441; only the 4 host-environment failures (3 in
  `test_agent_details` from Omarchy's live Codex collector, 1 in `test_dart_installers_parity`).
- **Preview build:** `tools/flutter-dev build` built
  `.flutter-previews/preview-t49m4_hv/flutter_app/build/linux/x64/release/bundle/maprisma` (with `lib/maprisma-core`
  and the reports, ask-ai and ai-project-center feature plugins); bundle check passed (no Python in the bundle or the
  app sources).

## Waiting for Uwe's go-ahead
- **Step 3** (real Hyprland run on the "test" project against `maprisma-wlan-monitor`, `maprisma-llm-monitor`,
  `maprisma-home`): wait for Uwe's OK before running it, since it commits (and with Allow push pushes). Note: the
  "test" project's store (d2f51572…) is in CachyOS's home, not in Omarchy's
  `~/.local/share/maprisma/ai-project-center/`.
- **Step 4** (F12 screenshots).
- **Step 6** (sister project `omarchy-ai-agents-map`) is being ported in parallel on its branch `task/project-access`.

## Still to do on Omarchy
1. **Re-probe with Omarchy's versions** (codex 0.171.0, agy 1.5.15, pi 1.6.0, claude; run `<cli> --version` first,
   mise updates them). Use the argv now in `adapters/*.toml` (`run`, `run_commands`, `run_commands_push`):
   `docs/tasks/104-probe.sh --setup`, then for example
   `docs/tasks/104-probe.sh codex-cmd $(python3 -c "import tomllib,shlex;print(shlex.join(tomllib.load(open('adapters/codex.toml','rb'))['project']['run_commands']))")`.
   (Watch the quoting of JSON words like agy's `--settings`; paste those by hand if needed.) Add the results as
   "Agent probes (Omarchy)" to the review file. Settle there:
   - agy: do allowed commands have network (`cargo fetch`, `npm install`)? Declared `network = false`.
   - Codex 0.171: is `.git` still read-only in `workspace-write`, and is `--add-dir .git` still accepted? (Codex no
     longer opens `~/.local`: it can't install, by design, round 1.)
   - Claude: do the `--allowedTools` words still end at the next option?
   If a fact differs, fix the toml, and with it the permissions sentence and its 8 translations
   (`translations/*.json`, the KEYS in `tools/flutter-assets.py`, then `python3 tools/flutter-assets.py`).
2. **Copilot** (1.0.114): probe its `run` (declared: edit only, no shell). Check whether rules like
   `--allow-tool='shell(cargo:*)'` work headless while `--deny-tool` stops the rest; only if a real run proves it, add
   `run_commands`/`run_commands_push` and capabilities. **No new `[project]` tables for other agents in this task**:
   write one line per adapter without `[project]` (bionic, crush, cursor-agent, dsh, gemini, grok, hermes, muse, omp,
   openclaw, opencode; and kimi, qwen, amp, kiro-cli, which have no adapter) in `docs/adapter-format.md`: which flags a
   read-only, edit and commands profile would need.
3. **Real run on Hyprland** (the acceptance the "test" project failed): build Maprisma from the branch
   (`MAPRISMA_PUB_OFFLINE=1 tools/flutter-dev …`) and open the "test" project (id d2f51572…). Its window-position
   edits are still uncommitted in `maprisma-wlan-monitor`, `maprisma-llm-monitor` and `maprisma-home` (`src/main.rs`,
   `src/window_size.rs`; check `git status` there first). With Edit project files the gap box should list test,
   install, commit and push; switch the lead to Edit + commands. **Ask Uwe before turning on Allow push or running
   it**: it commits to (and with Allow push pushes) real repos. `maprisma-home` has no remote, so its push stays a step
   left to Uwe. Then do that run's manual check: resize, wait 1 s, `config.json` has `window_size` and
   `window_position`, `kill -9`, reopen at the same size and place.
4. **Screenshots** (standing rule): the Team tab with the three levels and the risk note, the gap box, the gap
   dialog, a card with "Done, steps left to you" (F12 in the app). Put the useful ones in `docs/manual/images` if the
   manual shows that area.
5. **Review again** (CLEAN at a91dd663 on CachyOS) after any change made on Omarchy, by Antigravity (`agy -p "<review task>" --mode plan --sandbox`; its answer is the next round in
   `docs/reviews/104-project-access.md`; the author fixes and answers under each finding). Before each round:
   `tools/test-changed --base main --list` and the affected tests; the complete suites once at the end
   (`MAPRISMA_PUB_OFFLINE=1 tools/flutter-dev check`, `python3 -m unittest discover -s tests -q`,
   `UV_OFFLINE=1 tools/typecheck.sh`). `tools/test-changed` needs `FLUTTER_ROOT=/mnt/Data/flutter`.
6. **Sister project:** AI Agents Map (`/mnt/Data/Projects/omarchy-ai-agents-map`, 2.1.9) has the same profiles and the
   same gap (`adapters/claude.toml` `run` without Bash). Port after 104 is CLEAN, as its own task there. Don't edit the
   installed plugin checkout (`~/.config/omarchy/plugins/ubruckhaus.ai-agents-map`); sync from the dev repo.

## Known limits
- Codex Edit + commands can't commit in a git **worktree** (`.git` is a file there; `--add-dir .git` doesn't open the
  real git dir). Maprisma's own worktrees are such a case.
- Claude's Bash is not sandboxed: the allow list (build/test/check subcommands, `./install.sh`, `./build.sh`, `makepkg`,
  `pgrep`, git status/diff/log/show/add/commit/rev-parse/branch) fences the agent's own commands; the project code its
  builds and tests run is not fenced. Restarting a running tray or window process after an install is not in the list,
  so it ends up in `not_done`.
- Codex Edit + commands commits but doesn't install (no install target is opened in its sandbox).
- Needs from keywords can be wrong ("do not push" still counts push). The box says "Guessed from the words of the goal
  and plan", and **Leave these to me** approves anyway. A plan the planner wrote ends with a `needs` block instead.
- Old approvals (no `accepted_gaps` in the store) stay valid and are not checked for gaps; the next approval is.

## Don'ts
- No push, release, install or signing (Uwe's), no merge (Uwe merges, in `/mnt/Data/Projects/maprisma`). No global
  agent settings rewritten.
- Probes write only in `$XDG_RUNTIME_DIR/probe-104`, `~/.local/share/probe-104` and `/tmp/probe-104-outside`; run
  `docs/tasks/104-probe.sh --clean` afterwards.

## Agents on Omarchy (as seen 2026-11-23)
Versions are the newest installed under `~/.local/share/mise/installs`. Run `<cli> --version` there
first, because mise auto-updates them.

| Adapter | Command | Installed | `[project]` in Maprisma today |
|---|---|---|---|
| claude | `claude` (mise) | 2.1.330 | yes: run has no Bash |
| codex | `codex` (mise) | 0.171.0 | yes: shell, network off |
| agy | `agy` / `antigravity` (mise antigravity-cli) | 1.5.15 | yes: review-needing commands denied |
| pi | `~/.local/bin/pi` (mise pi) | 1.6.0 | yes: read-only only |
| copilot | `copilot` (mise) | 1.0.114 | no |
| crush | `crush` (mise) | 0.102.0 | no |
| cursor-agent | `cursor-agent` (mise) | 2026.11.22 | no |
| opencode | `opencode` (mise) | 2.4.0 | no |
| omp | `omp` (mise github:can1357/oh-my-pi) | 19.1.0 | no |
| hermes | `~/.local/bin/hermes` → `~/.hermes/hermes-agent/.hermes/bin/hermes` | ? | no |
| dsh | `dsh` shim | check; no mise install dir seen | no |
| grok | `grok` shim, `~/.grok` exists | check; no mise install dir seen | no |
| muse | `muse` shim | check; no mise install dir seen | no |
| gemini | no binary found, `~/.gemini` exists | check | no |
| goose, bionic, openclaw | no binary found | skip unless found | no |

Installed but with **no Maprisma adapter yet**: kimi (kimi-code 2.7.2), qwen (0.26.6), amp, kiro-cli, and
the shims devin, kilo, freebuff, commandcode, mcode, ori. Note them in `docs/adapter-format.md`, but don't
add adapters in this task.

Enabled agent add-ons in AI Agents Map on Omarchy: agy, bionic, claude, codex, copilot, crush,
cursor-agent, dsh, hermes, omp, openclaw, opencode, pi.
