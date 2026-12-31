# 147 · Automatic tuning retries

## Round 1 (Antigravity, 31 December 2026, 6e5e0874)

**CLEAN**. Read-only review of the private server, ordinary benchmark, Ollama requests, both fingerprints, saved-window protection and display of withheld results.

## Round 2 (Antigravity, 31 December 2026, 9b5a2eff)

**CLEAN**. Follow-up review of the physical batch floor. The author aligned retries with the Advanced editor’s minimum of 64. An existing smaller batch never increases.

## Behavior verified

- A disposable Linux server and simulated GPU exercised the private socket and real sampler. At 452 MiB free, the tuner stopped its child and waited for exit. The new server launched with 90,112 tokens and physical batch 512 after the first launch at 98,304 and 1,024. It received 89,856 synthetic tokens. The logical batch stayed at 2,048. No real model was loaded. The earlier live test used a manually reduced temporary preset.
- Private trials have three attempts in total. The first reduction removes at least one sixteenth of the window, the next a quarter, rounding down to 4,096-token steps. A failed expansion retains the prior success. Missing measurements, busy providers and changed files cannot produce an unverified fallback.
- Ordinary llama.cpp benchmarks can recover from a failed combined speed run or try smaller timed batches when measuring memory. Their context remains an estimate. Ollama can retry twice between its upper request and the verified baseline. Its response must match the requested model, window and memory budget. It does not test a full prompt.
- Strata controls its own native tuning. Jan, LM Studio, KoboldCpp and vLLM time loaded models. Explicit draft checks still test the exact request. An automatic run cannot replace a larger saved window. A user can review the measured values and confirm a reduction in Advanced.

## Validation

- The protocol tests, tuning parity test, 101 focused core tests and seven focused app tests passed. After the floor change all 17 llama.cpp tests passed again. The manual checks passed and all eight PDFs were rebuilt. The translation tool still flags eight unrelated sections whose English text has changed.
- Ran the steps of the offline Flutter check in parallel. Dart formatting and analysis passed. The full core suite passed 1,290 tests with nine skips and three failed supervisor handshakes during concurrent validation. All three passed when rerun serially. All 69 differential cases and the compiled transport check passed. The app analyzer reported the existing 164 deprecation notices and no warnings or errors. The full Flutter suite passed 980 tests with one skip.
- Both the isolated preview build and its bundle audit passed. The shared CachyOS preview at 9b5a2eff passed the Plasma service preflight and checksum validation. The previous bundle is archived. Signed desktop add-ons and personal tuning files are unchanged.
- The full Python reference suite passed 1,464 tests. It printed resource warnings for open handles. Offline type checking passed.
