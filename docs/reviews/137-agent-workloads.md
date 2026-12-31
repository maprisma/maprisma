# Agent menus and document retrieval

## Round 1 (Antigravity, 2026-12-31, commit 19d49ca1)

1. **Major** `packages/maprisma_core/lib/src/agent_benchmark.dart:116–137` Direct request failures, including HTTP errors, timeouts and error events, can discard the earlier samples and the answer and file checks. An error in the response stream can look like an unavailable setup.
   > Fixed in 05355bfa. A failed direct document request produces an error row. Stop after the failed pair, keep completed pairs, block draft promotion and reject changed bindings separately. Added tests for HTTP 400, an error in the event stream and a truncated stream. Advice distinguishes bad answers, context limits and incomplete measurements.

## Round 2 (Antigravity, 2026-12-31, commit 05355bfa)

Confirmed that direct failures preserve earlier pairs and changes to a binding invalidate the evidence. Two advice issues remained.

1. **Major** `packages/maprisma_core/lib/src/agent_benchmark.dart:232–234` Context or retrieval advice can hide a basic test failure.
   > Fixed in 20c76af6. Give incomplete measurements priority, check basic answer and file failures and then offer document-specific advice. Added cases for simultaneous failures.
2. **Minor** `packages/maprisma_core/lib/src/document_benchmark.dart:63–66` When a context overflow and a missed answer occur together, advice depends on which request was first.
   > Fixed in 20c76af6. Within a pair, incomplete readings outrank context overflow and overflow outranks an incorrect answer. Tested both orders.

## Round 3 (Antigravity, 2026-12-31, commit 20c76af6)

**CLEAN**. Confirmed the advice precedence and the tests for either order.

## Linux checks

- Protocol check and 8 protocol tests, 5 language and manual checks, 7 targeted widget tests and 51 focused Dart tests passed. The focused run after the review fix passed 52 Dart tests and analysis. After the advice corrections all 54 targeted tests and analysis passed. The wider suites started before the fix. Eight unrelated manual sections remain flagged for translation updates. The interface and HTML manuals cover all eight languages. Packaged PDFs still need a refresh.
- Screen captures and a separate widget run checked right-click menus and Details for a local provider and a connected agent. Menus omit Diagnostics and Tuning. The agent's Details actions reached the selected agent and provider. Provider Details retained Diagnostics and Tune for this PC. An unconnected agent offered no setup shortcuts.
- The first live worker used disposable Pi, Hermes and OpenClaw profiles with the same Qwen3.5 0.8B model on llama.cpp and Ollama. Hermes returned all three codes at all three stages, but missed the file answer. Pi and OpenClaw stopped after the first pair. The initial timings included identity checks. The final implementation excludes these scans and measures time to the first CLI chat request separately.
- Core formatting and analysis, Flutter formatting, offline type checking and the packaged Linux bundle audit passed. Flutter analysis reported 162 existing deprecations. Flutter passed 951 tests with one skip.
- The CPU-limited core suite stopped the full offline check with 1,157 passes, 10 skips and 51 failures. The serial retry passed 38. The remaining 13 failures in dictation, feature discovery, map and usage checks matched task 136 by name. Python ran 1,462 tests with four failures in agent details and item detail parity. All four failed again and matched task 136 by name.
- All 69 differential tests passed, including an agent activity fixture in an isolated PID namespace. The AOT release transport check passed.
- The rebuilt preview cancelled a Pi trial at the start of the document stage. It then exercised OpenClaw, Hermes and Pi followed by the reverse order. Hermes with Ollama passed the three paired retrieval stages twice, reaching 8,017 total input tokens through the agent compared with 6,274 directly. It used the file tool but missed the file answer both times. Pi with llama.cpp passed the basic and file checks twice and failed exact retrieval on the first document both times. OpenClaw with Ollama passed the file check but missed the basic answer and the first document twice. Every direct document request passed. No agent setup passed every check. The highest CPU reading was 71.5 °C and GPU hotspot 68 °C. Both temporary services stopped and ports 8080 and 11434 were free afterward.
