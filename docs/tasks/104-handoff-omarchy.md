# 104 Handoff: run task 104 on Omarchy (all agents installed there)

Written 2026-11-23 on CachyOS, from a look at the Omarchy disk (`/mnt/omarchy/@home/uwe`). Task:
`docs/tasks/104-project-access.md`. Branch `task/104-project-access` (commit 57e8f229 on main 221643b9,
docs only, no code yet), worktree `/mnt/Data/Projects/maprisma-claude`. `/mnt/Data` is the same disk on
both systems, so start in that worktree.

## Why Omarchy
CachyOS has only claude, codex, agy and pi. Omarchy has almost every agent Maprisma has an adapter for,
so every agent's real headless behaviour can be checked there. The task says "verify with a real run,
not the help text".

## Agents on Omarchy (2026-11-23)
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

## Steps
1. On Omarchy, in `/mnt/Data/Projects/maprisma-claude`: `git switch task/104-project-access`, then read the
   task and `AGENTS.md` (Working together).
2. **Probe every installed agent** in a throw-away git repo (e.g. `$XDG_RUNTIME_DIR/probe-104`) with a
   bare local remote, so a push has a target and nothing real is pushed. The repo holds a tiny `Cargo.toml`
   crate and an `install.sh` that writes to `~/.local/share/probe-104`. For each agent, with its
   current `[project] run` argv and then with the candidate `run_commands` argv, ask it to:
   `cargo test`, `./install.sh`, `git commit -am probe`, `git push origin main`, and write a file outside the repo.
   Record for each: allowed / denied / asked (hangs) / failed, and why. This fills the `capabilities`
   table (`edit, shell, network, outside_project, git_commit, git_push`).
   - Unset Maprisma variables (`MAPRISMA_*`) and use `--strict-mcp-config` / no hooks as the argv do.
   - Put a timeout on every run (`timeout 300`), because an agent waiting for approval in print mode would hang.
3. Save the probe table in `docs/reviews/104-project-access.md` under "Agent probes (Omarchy)", with
   versions and the date. The task's agent table is then updated from it.
4. For agents without `[project]` (copilot, crush, cursor-agent, opencode, omp, hermes …): only record
   which flags a read-only / edit / commands profile would need. No new tables in this task (task scope).
5. Then implement in the order protocol → core → gui (`tools/test-changed` green per commit), as the
   task says. Review by Antigravity (`agy -p … --mode plan --sandbox`) until CLEAN.
6. **Sister project:** the Omarchy plugin AI Agents Map has the same profiles. The dev repo
   `/mnt/Data/Projects/omarchy-ai-agents-map` (2.1.9, c75928c) has `adapters/claude.toml:160`
   `run = … --tools Read,Glob,Grep,Edit,Write,Agent`, so it has the same gap. Port it after Maprisma's 104
   is CLEAN, as a separate task there. The installed plugin checkout
   (`~/.config/omarchy/plugins/ubruckhaus.ai-agents-map`, branch `maprisma-parity`, 2026-11-20) is older:
   don't edit it directly; sync from the dev repo.

## Leftover from the "test" project (not part of 104)
The window-position edits that run made are uncommitted in `maprisma-wlan-monitor`, `maprisma-llm-monitor`
and `maprisma-home` (`src/main.rs`, `src/window_size.rs`). They are not built, tested or installed.
The run's own position test only means something on Hyprland, so it can be done on Omarchy. Ask Uwe
before committing or pushing. Home has no remote.

## Don'ts
- No push, release or signing (Uwe's). No global agent settings rewritten.
- Probes write only in the throw-away repo, `~/.local/share/probe-104` and the bare remote. Delete all
  three afterwards.
