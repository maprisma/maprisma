# 144 · Desktop clients and local agent sessions

## Goal

Give Linux users a separate entry point for Codex, ChatGPT and Claude desktop
or web clients. Let compatible Codex CLI and Claude Code users choose a local
Ollama model for one terminal session without changing their normal account
or model. Show the difference between launching an app and configuring a CLI.

## Routes and UI

- desktop.clients lists known desktop and web options. desktop.launch_client
  takes only a known id and a fixed destination. No commands or URLs from UI.
- agents.details advertises actions.ollama_session. agents.ollama_models
  lists eligible local models. sessions.start accepts an explicit optional
  ollama_model for the internal terminal only.
- Keep the ordinary start controls and the context menu unchanged. Use a
  separate choice with a confirmation before starting a local session.

## Acceptance

- Validate the agent, provider, selected model and loopback destination in
  the core. Reject stale, remote, implicit and unsupported selections.
- No permanent provider edits. Verify with temporary homes, recording
  executables and widget tests. Keep routine checks isolated. For the requested
  host test, detect an external Claude Desktop install, import the author-signed
  add-ons and install ChatGPT through Maprisma. Verify the shared desktop launcher.
  Keep accounts, live inference, browser launches and benchmark history outside
  the test.
- Treat launcher detection and web access as separate capabilities. Do not
  present a browser shortcut as an installed local inference client.
