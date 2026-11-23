# 104 Project access: reviews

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
