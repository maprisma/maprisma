# Benchmark local agent connections

## Round 1 (Antigravity, 2026-12-31, implementation against e3f80681)

1. **Minor** `packages/maprisma_core/lib/src/agent_benchmark.dart:373–399` A streaming CLI can exit as soon as it receives the completion event. When the provider holds its HTTP response open, the relay can still be active and mark a correct result as failed.
   > Fixed in f7236ac2. Stop reading at the terminal event, settle the local exchange and then send the event to the CLI. The regression test keeps the upstream response open until after the downstream score has been checked.

## Round 2 (Antigravity, f7236ac2)

CLEAN. The reviewer verified the stream ordering and the delayed EOF regression.

## Linux checks

- Protocol verification and contract tests passed. The focused run passed 47 core and 55 Flutter tests. The sandbox also passed eight checks using temporary settings and a fake provider with the installed CLIs.
- Real GPU runs used the same Qwen3.5 0.8B Q8 GGUF with 65,536 tokens configured on both llama.cpp and Ollama. Pi passed the arithmetic and file checks on both providers. Hermes missed the exact file answer and OpenClaw missed the exact arithmetic answer on both. All six paths demonstrated a read call and a tool response containing the random marker. Cancelling Hermes stopped the task and removed its temporary socket. No preset was changed.
- Ollama used the short arithmetic budget on reasoning until the benchmark explicitly requested no reasoning. The setting is scoped to the benchmark.
- The full offline check stopped at the core tests under a CPU quota with 1,081 passes, 10 skips and 47 failures. A serial retry passed 34. The other 13 match the previously verified baseline in dictation, feature discovery, map and usage checks. The final streaming fix and regression passed the focused tests.
- Offline type checking, Dart formatting and analysis, and the compiled release transport check passed.
- Flutter analysis passed with 161 nonfatal deprecation notices. The full Flutter suite passed 908 tests and skipped one.
- The Python suite ran 1,462 tests with seven errors and five failures. The 12 affected tests ran again after the implementation was complete. Eight passed, leaving the same three agent detail failures and one item detail failure as the preceding task.
- All eight manual sources include the benchmark paragraph, with both action names checked against the app translations. The packaged PDFs have not been regenerated.
- All 69 differential checks passed. The Linux preview built successfully and passed its bundle audit. Pi passed both exact checks again using the packaged core with llama.cpp after f7236ac2. The full six-pair comparison preceded that streaming fix.
