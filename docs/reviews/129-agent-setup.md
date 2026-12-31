# Agent setup diagnostics and installation checks

Antigravity reviewed the working tree against c60fbd6f in read-only mode. Protocol 863c6d66, core 2384f45f and GUI 84ba3138 contain the reviewed changes. Locations refer to the respective review snapshots.

## Round 1 (Antigravity, 2026-12-31, base c60fbd6f)

1. **Minor** `flutter_app/lib/main.dart:3064` A second action could start while the configuration preview rechecked the agent binding.
   > Fixed in 84ba3138. A non-closable progress card holds the busy state during the recheck.
2. **Minor** `flutter_app/lib/main.dart:3108` Losing the selected model after Apply, Undo or tuning could report a successful operation as failed.
   > Fixed in 84ba3138. Initial reads and refreshes share the same fallback to diagnostics.

A separate read-only UI pass found no additional problems with model locking, draft separation and secondary-click navigation.

## Round 2 (Antigravity, 2026-12-31, base c60fbd6f)

1. **Major** `flutter_app/lib/main.dart:3029,3116` After a model switch during tuning, a rejected preview could open diagnostics twice or reopen settings for a different model.
   > Fixed in 84ba3138. Exit the tuning flow when the binding check aborts.
2. **Minor** `packages/maprisma_core/lib/src/plan_worker.dart:819` A private benchmark request could still ask for a quiet goal even though it chooses fast batches.
   > Fixed in 2384f45f. The route and worker now use the same goal validator. Quiet recommendations remain available.

## Round 3 (Antigravity, 2026-12-31, base c60fbd6f)

1. **Minor** `packages/maprisma_core/lib/src/agent_catalog.dart:371` Package manifests between 512 KiB and 1 MiB were accepted only by the Python reference.
   > Fixed in 2384f45f. Both readers use a 1 MiB limit. Regression cases use a large manifest.
2. **Minor** `packages/maprisma_core/lib/src/agent_catalog.dart:241,305` A colon in a configured shared directory could split the lookup into unintended path entries.
   > Fixed in 2384f45f. Reject path separators in shared roots and versioned binary directories, including nested archive names.

## Round 4 (Antigravity, 2026-12-31, through 84ba3138)

CLEAN. The final review checked manifest handling, shared and nested executable layouts, path validation, the GPU temperature split, thermal protection, persisted readings, protocol and translations.

## Linux validation

- All 17 clean install previews returned results. Twelve accepted a custom parent folder. The final bundled core rediscovered all 17 isolated installs. Setup tests covered supported local connections, MCP configuration, first-run wizards and login previews. Personal logins and privileged system package transactions were excluded.
- Six agents passed package, default mise and shared mise checks including 18 setup wizard runs. Gemini, Goose and Grok passed default and shared installs. Muse required its corrected manual command. The external DeepSeek Harness install came from npm. Bionic used an existing distribution and a private virtual display.
- Pi removal and reinstallation preserved agent settings. Pi, Hermes and OpenClaw completed real local arithmetic and file reads with the same small model at a configured 65,536 tokens. Output formatting varied. Hermes CLI was functional despite a desktop theme step failing in isolation. Ollama completed two context trials and the final bundle recovered six telemetry samples across restart.
- Protocol and core analysis passed. 139 related core tests passed across the broader focused run, followed by 96 tests after the last changes. The final focused Flutter run passed 119 tests. Flutter analysis reported informational deprecations. All 71 related Python tests passed.
- The full core run reported 1,084 passes, 10 skips and 33 failures under a CPU quota. Serial retries cleared 20. The remaining 13 also failed on c60fbd6f in dictation, feature discovery, map and usage cases. The full Python run reported seven failures in 1,462 tests. After the reference update and isolated retries only three agent details cases and an item details comparison remained. All four failed on the base as well. A disk comparison passed once free space stabilized.
- The check script stopped at core tests. The remaining checks ran separately. All 69 differential cases passed across the initial and resumed runs after correcting bootstrap-only fixture profiles. The compiled transport, offline type check, isolated Linux preview build and bundle audit passed. The full Flutter suite passed 897 tests with one skip.
- Windows and CachyOS remain unverified. The real agent benchmarks used external isolated harnesses. In-app end-to-end agent scoring, profile history across different hardware and automatic tuning of agent-specific settings remain follow-up work.
