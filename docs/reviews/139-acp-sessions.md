# Follow-up timings for local agents

## Round 1 (Antigravity, 2026-12-31, commit e6cb3d7f)

1. **Minor** `packages/maprisma_core/lib/src/benchmark_sandbox.dart:288–293` When a gateway exits before opening its socket, checking the PID alone can miss an unreaped process. The session can wait until the outer timeout.
   > Fixed in db52e517. Require a live process state and cap the listener wait at 300 short polls. Exercised an immediately exiting gateway in the real sandbox under an eight-second deadline.

The live check also found that the small model could return OpenClaw's silence marker. The agent finished its turn with no visible text. The original implementation refused the test generically. Changes db52e517 and 166a102b now distinguish a completed silent turn from an interrupted or malformed exchange. The UI suggests trying another model. A refusal creates no result.

## Round 2 (Antigravity, 2026-12-31, commit 166a102b)

**CLEAN**. Confirmed startup state and deadline checks, empty-answer handling, regression tests and translations.

## Linux checks

- The installed Hermes and OpenClaw adapters each completed three synthetic turns in a private network against a loopback responder. OpenClaw used a fresh gateway. The isolated Hermes profile disables automatic title generation to avoid an extra request.
- All 75 initial focused core tests and 77 after the fixes passed. Dart analysis reported no issues. The initial 94 setup, comparison and provider UI tests and 15 setup checks after the diagnostic passed. All five localization and HTML manual checks and eight protocol tests passed. The interface and HTML instructions cover eight languages.
- In the packaged preview, cancelling either ACP test left no history. With the small Qwen3.5 0.8B model, Pi and Hermes supplied three verified replies each. The silent OpenClaw result produced the dedicated refusal and no stored run.
- A 32,768-token llama.cpp slot correctly excluded Hermes because the installed minimum was 64,000. With one 65,536-token slot on Qwen4 35B, all three agents answered all three prompts correctly. The worker recovered all three results after restart. The largest request contained 3,124 input tokens. This test establishes short-turn behavior only. The temporary providers stopped and the saved preset was unchanged.
- The full Dart run under CPU limits reported 1,171 passes, ten skips and 52 failures. The Flutter run reported 956 passes, one skip and one failure. These runs overlapped the new silent-turn diagnostic and used stale compiled code for the updated ACP and refusal tests. On the final tree, all 92 related Dart and 94 Flutter tests passed, including those tests. Two unrelated timing failures also passed on a separate retry.
- The remaining 13 Dart failures matched the previous baseline by name. Of 1,462 Python checks, six initially failed or errored. Two passed on retry and the other four matched the prior baseline. These unrelated failures remain open.
- Protocol verification and eight protocol tests, five HTML and translation checks, offline type checks, Dart analysis and formatting passed. Flutter analysis reported 162 informational notices. The 68 general differential cases, one isolated PID case, release transport check and Linux bundle audit passed.
