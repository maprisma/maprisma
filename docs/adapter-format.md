# Agent adapters as data

Today every agent adapter is a Python module (`harness_<command>.py`): built into the AI Agents
Map plugin, and copied as `addon.py` into a signed Asterism add-on (`agent-<command>`). Most of it
is facts — paths, install ways, sign-in commands, security settings — wrapped in code.

**Proposal:** an adapter is a file of facts, `agent.toml`. Code stays only where a fact cannot say
it (hooks, below).

## Why

- **Less code to sign and review.** A data-only add-on runs nothing of its own; the Add-ons page can
  say so ("brings no code"), and the marketplace review of the plugin reads facts, not programs.
- **New agents without programming.** Someone can describe a new agent by copying a file.
- **One source again.** The plugin and the add-ons read the same `adapters/<command>.toml` from the
  Asterism tree (`tools/sync-plugin.py` ships them), instead of a module copied into each add-on.
- **Checked on load.** Every key has a type; an unknown key or a wrong type is refused with a
  message on the Add-ons page, before anything uses it.

## What stays code (hooks)

Five adapters need more than facts; they keep their code in `adapters/<command>.py` beside the TOML
(in an add-on: `hooks.py`, signed and loaded from the verified bytes like everything else). The TOML
says `"hook"` (or `hook = true`) where a hook is used; the functions have fixed names
(`adapter_data.HOOKS`):

| Hook | Who | What it does |
|---|---|---|
| `sessions()` | Hermes, OpenCode | reads its SQLite session store (numbers only) |
| `local_llm_connected/active/transform` | Hermes, OpenCode, Pi, DeepSeek Harness | edits the agent's config text to point it at a local LLM (`[local_llm] files`, `hooks = true`) |
| `skills_listed`, `skills_write` | Hermes (YAML text); Pi writes only | keeps a folder list in the agent's own settings |
| `mcp_read`, `mcp_write`, `mcp_native` | DeepSeek Harness (YAML profile); OpenClaw writes only (JSON5) | an MCP format the app does not know |
| `security(report)` | OpenCode | its permission field takes several forms |
| `details(details)` | none yet | its model and providers, from settings no reader of the app knows (`[details] hook = true`) |
| `models_choices(current, home)`, `models_plan(model, home)` | none yet | the online models it can be switched to, and the switch (`[models] hook = true`; plan returns `(file, old text, new text, provider)`) |

A data-only add-on is shown as "Brings no code", one with hooks as "Facts about the agent, and a
little code for what facts cannot say (hooks.py)".

## Facts beyond the example

| Fact | For | Meaning |
|---|---|---|
| `skills.listed = {file, format, key}` | Oh My Pi, Crush, Grok | extra skill folders a settings file lists (json or toml, dotted key) |
| `mcp.defaults = {…}` | Muse | top-level keys its MCP file must have (`schema_version = 1`) |
| `also = "<file>"` on a security rule | Copilot | a second (JSON) file holding the list when the first does not |
| `keys_where = {…}` on a security rule | Codex | the table's keys whose entry has these values (`trust_level = "trusted"`) |
| `login_status = {argv, no, yes}` | Cursor CLI | a command whose output says whether it is signed in |
| `installer = "<name>"` | Antigravity CLI | an installer the app has (`adapter_data.INSTALLERS`) |
| `sessions.reader`, `update.latest` | Claude Code | readers the app has (`adapter_data.READERS`, `LATEST`) |
| `install_marks = ["~/…/", "/…/"]` | OpenClaw, Hermes | a program by its name outside its package (`package_only`) or at `~/.local/bin` (`own_install_counts = false`) still counts when its real path, or a small script's text, holds one of these (`~/.openclaw/`, `/node_modules/openclaw/`; `~/.hermes/`, `/hermes-agent/`); a script that runs mise never does (`agents.proven`) |
| `home = "~/…"` | every agent | the folder of its settings (shown in its card, counted on Disk space) |
| `activity = ["~/…"]` | most agents | files and folders whose last change is its last use |
| `details = {reader, dir}` | most agents | its model and providers, by a reader the app has (`adapter_data.DETAIL_READERS`; `dir` for `pi`) |
| `models = {reader}` | Claude Code, Codex | the online models the map can switch it to (`adapter_data.MODEL_READERS`) |
| `program_dir = "~/…"` | Hermes | its program inside its data folder (measured once, as the program) |
| `start = [words]` | DeepSeek Harness | arguments ▶ starts it with (`["--profile", "web"]`), plain words |
| `web_search = true` | Claude Code, Codex, Gemini, Grok, Copilot, Cursor | it searches the web itself (no MCP server needed) |
| `chat_app = true` | LM Studio Bionic | a chat app, not a coding agent in a terminal |
| `herdr = "<name>"` | Cursor CLI | herdr's name for it when it is not the command |
| `access.logout = [argv]` | Claude Code, Codex | its own sign-out, run in a terminal when its line to a provider is dropped |
| `research = {argv, stdin}` | Claude Code, Codex | one web look-up with no other tools, the prompt on stdin (`stdin = true`, required since 2.2.4; `{schema}`: the answer's JSON schema file) |
| `rewrite = {argv}` | Claude Code, Codex | one prompt on stdin with no tools at all (`{answer}`: the file it writes its answer to) |
| `closed = {background, task, mcp_off}` | Claude Code, Codex | what closes it in when the map starts it (`agent_guard`): options put right after its program for its look-ups and rewrites (`background`) and for its task tabs (`task`: it must ask before each change, whatever its own settings say), and `mcp_off` once per MCP server in its `mcp` file (`{name}`; a name outside `A–Z a–z 0–9 _ -` refuses the run). Without it the map starts none of these for it |
| `tools = {file, key}` | Pi, Oh My Pi | the tools it is given (a JSON list) |
| `replies = {folder, depth, format, contexts}` | Claude Code, Codex, Pi | its session files (`~/…`, files `depth` folders down, a format the app has: `adapter_data.REPLY_FORMATS`) for the usage statistics box on its flowing line on the map (tokens per second, context size, context in use); `contexts`: context size by model name beginning (`""` for any) when its files do not say it |
| `subagents = {format, path}` | Claude Code, OpenCode | where it keeps its subagents (`~/…`) and in which form (a reader the app has: `adapter_data.SUBAGENT_FORMATS`; `claude-projects`: the project folders' `subagents/` with each one's `.meta.json`, `opencode-db`: the database's sessions with a parent): the mark in its box on the map while one works, and the subagents page (each one's type and task) |
| `plan_limits = {rpc, argv, home_env, store}` | Codex | its plan's limits where no Omarchy collector of it is found: asked of its own program (`argv`: plain words, starting with its command) over a protocol the app speaks (`adapter_data.LIMIT_RPCS`: `codex-app-server`, JSON-RPC `account/rateLimits/read`), only while it is signed in: one of its `access.files` is there (never read), or `store = {file, format, key, files}`, a plain setting (`~/…`, json or toml, dotted key), names a place other than `files` (default `file`), e.g. Codex's `cli_auth_credentials_store = "keyring"`, where only the program can tell. `home_env` (`CODEX_HOME`) moves its home: the access files and the store file are then looked for in that folder, each by its name. The program run is the installed one, found offline (`agents.real_program`: on PATH, `~/.local/bin`, `~/.npm-global/bin`, then mise's installed version), never a launcher that installs or updates it (mise's shims and wrappers, a link to mise, a script that runs mise such as Omarchy's); without one nothing is asked. No prompt, a timeout, the program killed afterwards. The answer is kept as Maprisma's own usage record (`~/.local/state/maprisma/usage/<command>.json`), with the home it was asked for (a digest of `home_env`'s folder: another home's limits never show) and what the program said (`signedIn`: its limits came, or an auth error); it counts only while the agent is signed in. With a `store` elsewhere the program's last answer decides: an auth error means signed out (the map's line is `available`), no answer yet means signed in as before; it is asked again either way. An add-on signed with only `rpc` and `argv` gets `home_env` and `store` from the app's own adapter |
| `security.sandbox`, `security.asks` | most agents | the settings that are its sandbox and say when it asks first (the Risks list) |
| `warn = {title, explain, fix}` on a security setting | Claude Code | a low risk shown while a choice of risk 1 is set |

`research`, `rewrite`, `ask` and `configure` commands start with the agent's own command and hold
each placeholder as an argument of its own: never a shell, never another program.

`[advise]` (an agent as the local helper) is retired since 2.2.8: the local helper is a model server
the app asks itself (one `POST /v1/chat/completions` to `127.0.0.1:<port>`, local_server.dart). An
add-on signed before still loads with its `[advise]` table; it is never read.

**No prompt in argv (2.2.4).** Every local account can read a process's arguments
(`/proc/<pid>/cmdline`), so no prompt text is ever put there. A run without a terminal (`[ask]`,
`[research]`, every `[project]` phase, `[rewrite]`) gets its prompt on stdin:
`stdin = true` (the text, UTF-8, NULs dropped) or `stdin = "agy-stream-json"` (one stream-json
user event, `{"event":"user","message":{"role":"user","content":[{"type":"text","text":…}]}}`,
and the answer read from the stream-json `result` event; Antigravity). An agent that cannot read
stdin gets a private file instead: `{prompt_file}` is its path, `{prompt_file_instruction}` the
fixed sentence "Your task is in <path>. Read that file and follow it." (exactly one of them, as an
argument of its own; not for `[research]`). The file is new for each run (mode 0600, random name)
in a 0700 folder, `$XDG_RUNTIME_DIR/maprisma/prompts` (else the app's private state folder), and
removed when the run ends. A `[task]` runs in a terminal tab (its stdin is the terminal): its one
placeholder is `{prompt_file_instruction}` or `{prompt_file}`; its file is
`~/.cache/maprisma/tasks/<digest>.md` (0600 in a 0700 folder, inside the home folder the tab starts
in, so the agent reads it without asking), removed after a day at the next task. `{prompt}`
is refused in `[ask]`, `[research]` and `[project]`: an add-on signed before 2.2.4 keeps its other
facts, but those tables are left out (`Adapter.refused`, `adapter_data.argv_prompt_tables`) and the
Add-ons page asks for an update; in its `[task]` `{prompt}` still means the instruction, never the
text. An agent add-on
signed before these facts existed gets them from the app's own adapter for the same command
(`harnesses.NEWER_FACTS`) until it is signed again.

`adapter_data.check()` refuses anything else; `tests/test_adapter_data.py` holds a snapshot of what
every file yields (made from the Python adapter it replaced) — after an intended change:
`python3 tests/test_adapter_data.py --update-snapshots`.

## The helpers export (`data/helpers.json`)

The other Maprisma apps (Playground, Launcher, Video Translator, …) offer any installed agent as
their "AI helper". They do not read the adapters; `tools/export-helpers.py` (stdlib only,
`python3 -I`) turns the adapters' `[ask]` and `[task]` into `data/helpers.json`, installed with the
app as `/usr/lib/maprisma/data/helpers.json` (`tools/build-release.py`, the AUR package copies the
bundle to `/usr/lib/maprisma`):

```json
{"version": 6, "helpers": [
  {"id": "claude", "name": "Claude Code", "command": "claude",
   "ask": {"argv": ["claude", "-p", "--tools", "", "…", "--no-session-persistence"], "stdin": true},
   "task": {"argv": ["claude", "{prompt_file_instruction}"]}, "verified": true}, …]}
```

- One entry per adapter that has an `[ask]` or a `[task]`; `id` is the file stem (= `command`).
  Order of preference: Claude Code, Codex, Gemini, Antigravity, OpenCode, Cursor, Copilot, then the
  rest alphabetically.
- `ask`: one prompt, one answer on stdout, no tools or read-only (`null` when the agent has no
  safe way to do it). Since version 5 (the file has version 5 or higher) only asks that take the prompt on stdin are exported:
  `stdin` is always `true`; there is no `{prompt}` in `argv` (an ask that needs a prompt file is
  exported as `null`). An adapter's `stdin = "agy-stream-json"` is exported as `true` too: its argv
  carries `--input-format stream-json`, from which maprisma-kit (`catalogAskFormat`) sends one
  stream-json user event on stdin and reads the answer from the `result` event. maprisma-kit 0.3.4
  ships version 4 and drops every entry whose `stdin` is not `true`; the installed file has version
  5 or higher (`MIN_VERSION`) so that it wins.
  Maprisma's Thinking time (`{effort}`) is left out: the agent's default.
- `task`: the agent started interactively in a terminal with a first prompt (`null` when it takes
  none). It asks before each step by its own settings; Maprisma's own task tabs add `closed.task`,
  the export does not. Its `argv` holds `{prompt_file_instruction}` (the caller writes the prompt to
  a private file, mode 0600, and puts "Your task is in <path>. Read that file and follow it." there
  as ONE argv element) or `{prompt_file}` (the file's path); never the prompt itself, never through
  a shell.
- An `[ask]` with `helper = false` stays Maprisma's own (OpenCode's first-agent test) and is exported as
  `null`: its tools cannot be switched off.
- `verified`: `false` when an entry says `verified = false` (taken from the agent's documentation
  only, not yet tried with it). Maprisma itself does not use such an entry (`adapter_data.in_use`,
  `Adapter.inUse`): no Test button, no "Do it with …", no first-agent test question, until someone
  has tried it and removed the line. Each entry has its source URL as a comment in the TOML.
- `version` goes up by one whenever the helpers change (at least 5: `tools/export-helpers.py`
  `MIN_VERSION`). After changing an `[ask]` or `[task]`:
  `tools/export-helpers.py` and commit `data/helpers.json`; `tests/test_export_helpers.py` fails
  while it is out of date, and the release build refuses to start.

## Texts and languages

Texts (descriptions, button labels, setting explanations) are written in English in the TOML. The
app translates them like its own: first the add-on's own `translations/<lang>.json` (same format as
the app's), then the app's catalog, else English.

## Example: Claude Code (`adapters/claude.toml`)

Everything `harness_claude.py` holds today, nothing more:

```toml
command = "claude"
name = "Claude Code"
label = "Claude"
icon = "U+F06C4"                      # Nerd Font glyph (the app draws its own SVG of it)
homepage = "https://github.com/anthropics/claude-code"
data = ["~/.claude", "~/.claude.json"] # its settings and sessions: never removed by the app

[[install]]                            # ways to install it, best first
kind = "mise"
spec = "claude"

[update]
self = ["claude", "update"]            # its own updater
latest = "claude-channel"              # a reader the app has: the newest version of its channel

[sessions]
reader = "claude-files"                # a reader the app has (~/.claude/projects)
note = "Numbers from Claude Code's session files (no text is read). The API value is what the tokens would cost at API prices, not what a plan costs."

[skills]
dirs = ["~/.claude/skills"]            # read by the agent itself
own = "~/.claude/skills"               # where the app's links go

[mcp]
path = "~/.claude.json"
format = "claude"
shape = "claude"

[access]
how = "A Claude Pro or Max subscription (claude.ai), or an API key from console.anthropic.com"
login = "claude auth login"
files = [".claude/.credentials.json"]  # only whether one exists is checked, never read
env = ["ANTHROPIC_API_KEY"]
extra_file = "~/.claude.json"          # optional: a JSON file with a true/false value ...
extra_key = "oauthAccount.hasExtraUsageEnabled"  # ... at this dotted path: paid usage beyond the plan on?
extra_url = "https://claude.ai/settings/usage"   # optional: the page where the user checks or changes it

[[access.logins]]
label = "Claude subscription"
argv = ["claude", "auth", "login", "--claudeai"]

[[access.logins]]
label = "API billing (Anthropic Console)"
argv = ["claude", "auth", "login", "--console"]

[security]
file = "~/.claude/settings.json"
format = "json"

[[security.settings]]
key = "permissions.defaultMode"
title = "Permission mode"
explain = "How much Claude Code may do without asking. It can be changed for one session with Shift+Tab."
default = "default"
recommended = "default"
terms = ["approval", "classifier", "bypass"]
choices = [
  { value = "default", label = "Ask first", explain = "Asks before it edits a file or runs a command.", risk = 1 },
  { value = "plan", label = "Plan only", explain = "Reads and plans; changes nothing until you agree.", risk = 0 },
  { value = "dontAsk", label = "Only what is allowed", explain = "Never asks: does only what your allow rules permit and refuses the rest.", risk = 0 },
  { value = "acceptEdits", label = "Edit without asking", explain = "Edits files in the project on its own, asks before commands.", risk = 2 },
  { value = "auto", label = "Automatic review", explain = "A classifier lets safe actions through and asks about the rest.", risk = 2 },
  { value = "bypassPermissions", label = "Bypass all checks", explain = "Does everything without asking. Only for a throwaway machine.", risk = 3 },
]

[[security.settings]]
key = "sandbox.enabled"
title = "Sandbox for commands"
explain = "Runs shell commands in a sandbox (bubblewrap on Linux): writes only in the project, network only to allowed sites."
default = false
recommended = true
terms = ["sandbox", "network"]
choices = [
  { value = true, label = "On", explain = "Commands are fenced in.", risk = 0 },
  { value = false, label = "Off", explain = "Commands run with all your rights.", risk = 1 },
]

[[security.settings]]
key = "permissions.disableBypassPermissionsMode"
title = "Block bypass mode"
explain = "Makes it impossible to start Claude Code with --dangerously-skip-permissions, even by mistake."
recommended = "disable"
terms = ["bypass"]
choices = [
  { value = "disable", label = "Blocked", explain = "Bypass mode cannot be switched on.", risk = 0 },
  { unset = true, label = "Allowed", explain = "Bypass mode can be switched on with a flag.", risk = 1 },
]

[[security.rules]]                     # lists shown under the settings, one entry per line
key = "permissions.allow"
title = "Allowed without asking"

[[security.rules]]
key = "permissions.ask"
title = "Always ask"

[[security.rules]]
key = "permissions.deny"
title = "Never allowed"
```

## How it is introduced (each step tested, nothing changes for the user)

Done: steps 1–4. All 16 agents are `adapters/<command>.toml`; 11 are facts only (with LM Studio
Bionic), 5 have hooks (Hermes, OpenCode, Pi, DeepSeek Harness, OpenClaw). No `harness_*.py` is left.
Add-on side of step 5 done too: an agent add-on is `addon.json` + `agent.toml` (+ `hooks.py`), never
an `addon.py`; `tools/build-adapter-addons.py` writes them. Left: regenerate the add-on repo with it
and sign once (Uwe).

1. **Loader:** `adapter_data.py` reads and checks an `agent.toml` and builds the same `Harness`
   object the Python module builds today (access, security, sessions from the declared facts).
2. **Proof:** Claude Code and Gemini CLI as TOML; a test builds both ways and requires *equal*
   results (every field, every security setting and choice).
3. **The other data-only adapters** (Codex, Copilot, Cursor CLI, Crush, Grok, Muse, Oh My Pi,
   Antigravity CLI): same test each; their `harness_*.py` go.
4. **The six with hooks:** `agent.toml` + `hooks.py`.
5. **Add-ons:** `tools/build-adapter-addons.py` writes `agent.toml` (and `hooks.py`) instead of
   `addon.py`; the Add-ons page shows "brings no code" / "brings code". **You sign them once more.**
   Old Python add-ons keep loading until then.

Local LLM adapters (`provider_*.py`) can follow the same way afterwards; they hold more code
(starting, stopping, model lists), so they come second.

## AI Project Center profiles

The optional `[project]` table declares `plan`, `run` and optional `setup` argv,
`permissions`, `model_option`, optional `provider_option`, `access_modes`, and
optional `native_subagents`, `subagent_option`, `subagent_definitions`. Every argv
starts with this adapter's own command; the prompt goes on stdin (`stdin = true`
or `"agy-stream-json"` in `[project]`, for every phase) or, for an agent that cannot read stdin,
into a private file (exactly one `{prompt_file}` or `{prompt_file_instruction}` argument per argv;
goose), never into argv. These are reviewed session profiles, never arbitrary user shell text.
Optional `[project.env.plan]`, `[project.env.run]` and `[project.env.setup]`
tables set fixed variables for that phase's process only, for an agent whose
approval mode has no flag. Only audited names are accepted (see below;
`PROJECT_ENV_NAMES` in adapter_data.py and `projectEnvNames` in adapters.dart),
because a variable such as `NODE_OPTIONS` or `PYTHONPATH` would load code into
the agent; each name has a fixed set of values (`GOOSE_MODE`: auto, approve,
smart_approve, chat; Copilot's `COPILOT_ALLOW_ALL`, `COPILOT_ASSISTED_APPROVAL` and
`GITHUB_COPILOT_PROMPT_MODE_EXTENSIONS`/`_REPO_HOOKS`/`_WORKSPACE_MCP`: only `false`, so a value the user exported cannot
weaken the profile; `COPILOT_AUTO_UPDATE`: only `false`). The profile fences
what the project and the model can make the agent do; the user's own deliberate
environment (sign-in commands such as `COPILOT_PROVIDER_API_KEY_COMMAND`,
telemetry such as `OTEL_*`, proxies) is passed through as the user set it. A
variable is turned off only when its user value would let the project itself
run code or load extensions (as `COPILOT_ALLOW_ALL=true` trusts the folder). An empty table counts as none. They override the user's own value and
are part of the plan approval.
`setup` must disable tools and project customization: it receives only the brief,
request and sanitized inventory in a private neutral working directory.

Planning and execution can select independent teams and models. Provider and
model flags affect that process only. Local selections require an existing map
connection to a running runtime and an exact model ID in both the agent's model
catalog and the runtime's served catalog. Conflicting provider aliases require
review. The proposal cannot invent a download, endpoint or agent installation.

`access_modes` defaults to `read-only` and `project-edit`; restricted adapters
declare a smaller set. Pi declares only `read-only`, because its tools do not
provide a filesystem sandbox. Its managed argv disables edits, shell commands,
MCP and extensions. `--offline` suppresses startup network checks, while inference
still uses the selected provider. CLI facts were checked against installed help
and [Pi's CLI documentation](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/docs/cli.md).

### Edit + commands (task 104)

- `run_commands`: the argv of the third level, **Edit + commands** (`project-commands`):
  edits plus a fixed list of build, test, install and `git commit` commands. With it,
  the default `access_modes` include `project-commands`; listing `project-commands`
  without `run_commands` is refused.
- `run_commands_push`: the same with `git push`, used only when the project has
  **Allow push**. It needs `run_commands`; without it Allow push falls back to
  `run_commands` and the push is a step left to the user.
- `[project.capabilities.<level>]` (`read-only`, `project-edit`, `project-commands`,
  `project-commands-push`): booleans `edit`, `shell`, `network`, `outside_project`
  (can install outside the project), `git_commit`, `git_push`. They are probed facts
  (see `docs/reviews/104-project-access.md`); a missing one counts as false. The
  planner compares them with the needs of the goal and shows the gaps.
- `denied_marker`: a line the agent prints when headless mode denied a tool and the
  turn ended without a report (agy: `jetski: no output produced`). A run with it in
  the output is not counted as done, even with exit 0.
- `[project.env.run_commands]` and `[project.env.run_commands_push]`: fixed
  variables for those phases, with the same audited names as the other phases.

Agents without `[project]` today, and installed CLIs without an adapter: what a
read-only, edit and commands profile would need (installed `--help` and official
docs, 2026-11-24). None has a profile until a real headless run proves it.

| Agent | Read-only | Edit | Edit + commands | Gaps |
|---|---|---|---|---|
| bionic | – | – | – | Desktop GUI app (LM Studio Bionic); no headless prompt CLI (`lms`/llmster only serve models). |
| crush (0.102.0) | – | – | `crush run` | `crush run` auto-approves; no argv tool allow lists or sandbox (needs `crush.json` `permissions.allowed_tools`/deny; `--yolo` root-only in some builds). |
| cursor-agent (2026.11.22) | `-p --mode ask\|plan --sandbox enabled` | `-p --trust --sandbox enabled` | `+ --force` | No argv allow/deny rules; `approvalMode=unrestricted` in user config overrides; `--trust` writes `.workspace-trusted`. |
| dsh (0.2.1-rc.2) | `dsh headless --permission-mode read-only --approval-policy never` | – | `--permission-mode workspace-write` (or `danger-full-access`) | User `defaultPreset` wins over `DSH_PERMISSION_MODE`; no edit-without-shell flag; the local sandbox keeps network. |
| gemini (0.70.0) | `-p --approval-mode plan` | `-p --approval-mode auto_edit` | `+ --allowed-tools 'ShellTool(...)' -s` (or yolo `-s`) | User/workspace policies outrank default-tier deny; plan mode turns into yolo headless; `-s` needs Docker/Podman. |
| grok | `-p --permission-mode dontAsk --deny 'Bash:*' --deny 'Edit:*' --sandbox read-only` | `-p --permission-mode acceptEdits --deny 'Bash:*' --disallowed-tools … --sandbox workspace` | `-p --always-approve --sandbox workspace\|strict` | Not installed/probed yet. |
| hermes (0.21.6) | – | `hermes chat --ignore-user-config --toolsets file -q` | `--toolsets file,terminal --yolo -q` | No read-only fence (the file toolset bundles `write_file`/`patch`); sandbox only via config/profile `terminal.backend`. |
| muse | – | – | `muse exec --disable-approval --disable-request-user-input --sandbox-network restricted\|enabled` | OS sandbox on by default; no read-only or edit-without-shell flags. |
| omp (19.1.1) | `-p --tools read,grep,find,ls --approval-mode write` | `-p --tools read,edit,write,grep,find,ls --approval-mode write` | `-p --approval-mode yolo` | No OS sandbox, no MCP switch-off flag; user `tools.approval` allow rules override always-ask; `read` fetches URLs. |
| openclaw (2026.10.4) | – | – | `openclaw agent --local --agent <profile> --message` | No argv tool/exec/sandbox flags: all policy is per agent profile in config. |
| opencode (2.4.1) | `opencode run --agent plan` | – | `opencode run --agent build --auto` | No edit-without-shell or tool deny flags (base policy allows `*`, plan only denies edits; rules need `opencode.json`/`OPENCODE_CONFIG_CONTENT`); no OS sandbox. |
| kimi (kimi-code 2.7.3, no adapter) | `--config`/`--config-file` `[[permission.rules]]` | same | `kimi -p` | `-p` always runs in auto mode (rejects `--plan`/`--yolo`/`--auto`); no CLI sandbox flag. |
| qwen (0.26.6/0.28.4, no adapter) | `qwen -p --approval-mode plan --exclude-tools write_file,edit,run_shell_command` | `--approval-mode auto-edit --exclude-tools run_shell_command` | `--approval-mode yolo --sandbox` | Sandbox policy in `settings.json`; MCP tools bypass `--core-tools`. |
| amp (no adapter) | `--settings-file` with `amp.permissions` reject rules | same | `amp -x --dangerously-allow-all` | No CLI sandbox flag; workspace `.amp/settings.json` can merge in. |
| kiro-cli (no adapter) | `kiro-cli chat --no-interactive --trust-tools=fs_read` | `--trust-tools=fs_read,fs_write` | `--trust-all-tools --sandbox` | Existing allow rules in `permissions.yaml` still apply; sandbox policy in `sandbox.json`. |

Also installed on Omarchy without an adapter, not looked into: the shims `devin`,
`kilo`, `freebuff`, `commandcode`, `mcode` and `ori`.
