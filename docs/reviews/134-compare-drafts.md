# Compare saved settings and tuning drafts

## Round 1 (Antigravity, 2026-12-31, commit 51719d48)

**CLEAN**. The read-only review covered the change from 199a9295 through 51719d48, including saved and proposed settings, identical input, retrieval scoring, privacy, temperature and memory checks, cancellation, the route contract and UI state.

## Linux checks

- Protocol verification and all eight protocol tests passed. The focused checks passed 65 Dart tests, 54 Flutter provider widgets and five localization and manual tests. All eight languages have updated UI and HTML manual text. Eight unrelated manual sections remain flagged for translation updates. The packaged PDFs still need a refresh.
- Qwen3.5 0.8B Q8 on the discrete Vulkan GPU retrieved all three codes from 32,768 identical input tokens at both a temporary 65,536-token baseline and a 262,144-token draft. Both showed partial coverage in the Flutter captures. Short warm medians were 378.3 and 371.3 tokens/s. The GPU hotspot peaked at 72 °C. These measurements do not establish full-window recall or sustained performance.
- A second comparison against an 8,192-token draft reached the 7,936-token target for that draft. Both settings scored 3/3 again. Cancelling halfway through another run returned no pair. The temporary preset and Pi settings stayed byte-identical.
- An isolated Ollama experiment verified the loaded context at 4,096, 8,192 and 4,096 and observed GPU use. Both sizes retrieved three of three codes from a shared 2,343-token request. Server-wide options still need separate testing before adding Ollama support to this control.
- The full offline check stopped at the core suite under a CPU quota with 1,145 passes, 10 skips and 35 failures. A serial retry passed 22. The 13 remaining failures exactly matched the previous task in dictation, feature discovery, map and usage checks. Formatting, core analysis, offline type checking and the Dart AOT transport check passed. Flutter analysis reported 162 nonfatal deprecations.
- The Linux preview passed the bundle audit. Its packaged worker compared 65,536 with 4,096 using 3,840 input tokens, scored 3/3 in both runs and left the three test files unchanged. A simulated preset edit at 50% stopped a second comparison before the draft could launch. The worker returned only a changed-settings refusal and removed the private socket.
- Flutter passed 941 tests and skipped one. All 69 differential cases passed across runs. The agent activity differential test collided with host PID 4103 and exposed an extra activity instance. The same fixture failed on 199a9295 and passed unchanged in a private PID namespace on this branch.
- Python ran 1,462 tests with five failures. System map parity passed on retry. Four failures in agent details and item detail parity matched the previous task exactly.
