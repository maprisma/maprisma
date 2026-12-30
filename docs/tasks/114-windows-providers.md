# 114 • Windows local providers, Ask AI, feature workers and usage refresh

## Goal

Restore local model loading, streaming Ollama pulls and KoboldCpp unload on Windows. Keep provider traffic on a verified loopback connection. Exercise Ask AI without real services or user data. Check worker replacement and prevent Windows from trying to open Unix executable updates through libc. Read Codex plan usage from a directly installed native executable with bounded cleanup of its process tree.

## Routes and UI

Existing routes, response shapes and UI stay unchanged. The Windows native bridge gains a separate pipe entry point for usage requests.

## Acceptance

- Verify same-account requests, refusal of redirects, download progress and the admin unload body against loopback fixtures.
- Run the provider, plugin and usage suites on Linux and Windows. Keep Windows tests for signed but incompatible updates and process tree cleanup.
- Exercise the complete Windows suite and record outstanding failures separately. Keep the candidate on the Windows readiness branch.
