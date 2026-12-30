# 112 • Windows model and session readers

## Round 1 (Antigravity, 2026-12-30, working tree based on 19c3030b)

1. **High** `packages/maprisma_core/lib/src/context.dart:68` Resolving a device path before validation can open a Windows pipe.
   > Reject non-drive paths, streams and special device names before opening a file. Verify the opened disk handle and read through it.
2. **Medium** `packages/maprisma_core/test/gguf_regular_test.dart:79` Creating a symlink can require additional privileges on Windows.
   > Isolate the link test. Only a Windows privilege error skips it.

## Round 2 (Antigravity, 2026-12-30, working tree based on 19c3030b)

1. **Medium** `packages/maprisma_core/lib/src/context.dart:79` The private session reader rejects shared model weights owned by a service.
   > Model reads use a dedicated read-only handle. Private session ownership checks stay intact.
2. **Medium** `packages/maprisma_core/lib/src/context.dart:69` Relative model paths were refused.
   > Turn the input into an absolute normalized path before validation.
3. **Medium** `packages/maprisma_core/lib/src/agent_details.dart:309` Windows could ignore an injected metadata reader.
   > ScanFiles now preserves the injected reader and provides the native default for Windows metadata.

## Round 3 (Antigravity, 2026-12-30, working tree based on 19c3030b)

1. **High** `flutter_app/windows/runner/history_file.cpp:54` Following a link to a network share could contact the server before checking its destination.
   > Check each parent without following reparse points, hold it until the file opens, and refuse a reparse point on the file itself.
2. **Medium** `packages/maprisma_core/lib/src/llama_tune.dart:166` A Windows path containing spaces could lose GPU settings from the environment file.
   > Parse the path up to the field delimiter and run the Windows tuning fixture in a directory with spaces.
3. **Medium** `packages/maprisma_core/test/gguf_regular_test.dart:91` A skipped link test would also skip checks for ordinary files.
   > Test a regular model independently of symlink support.

## Round 4 (Antigravity, 2026-12-30, d6fb5027)

CLEAN for the revised readers, native file handling, tuning and fixture changes. Separate review of normalized home-relative provider paths also returned CLEAN.

## Verification

- [Windows baseline on the 2.5.0 candidate](https://github.com/maprisma/maprisma/actions/runs/52745705038) built the release app, checked version 2.5.0+12, the core worker, both native libraries and add-on folder. All 18 model browser, provider and diagnostics widget tests passed. The full core suite had 796 passes, 20 skips and 216 failures before the reader changes.
- [Windows focused tests](https://github.com/maprisma/maprisma/actions/runs/52747169172) built both native libraries and passed all 40 GGUF, tuning, agent reader and model graph tests. The tested implementation and fixtures match d6fb5027. Tests cover a folder with spaces and a truncated GGUF. Windows directly reads regular files on local drives and refuses reparse points. Linux still accepts links to regular models.
- Linux passed the same 40 targeted tests. The real SmolLM2 header returned the llama architecture and 8,192-token native context. Linux preview and bundle validation, 874 Flutter tests (one skip), 1,462 Python tests with resource warnings, type checking, 69 differential tests and AOT validation passed. Core analysis passed. Flutter analysis reported 157 informational deprecations. The combined check stopped at five process failures under parallel load, all five passed serially. Remaining gates ran separately.
- [Windows desktop verification with the native model reader](https://github.com/maprisma/maprisma/actions/runs/52746809537) passed the release build and all 18 GUI tests. The broad core suite recorded 810 passes, 20 skips and 203 failures. That run predates the final reparse-point, path formatting and spaces fixes covered by the focused run. No Windows GUI was operated manually.
