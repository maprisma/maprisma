# 118 • Windows private files

Inspected the readiness changes against main and isolated this task against bdacf1f8. The temporary Windows test workflow stays on the verification branch. No route or GUI changes.

## Round 1 • Antigravity

CLEAN. The [first Windows run](https://github.com/maprisma/maprisma/actions/runs/52779614456) passed 32 of 33 tests. The export test reached the default 30-second timeout after the UTF-8 correction. It launches five Dart CLI processes and one MCP process from source. The test now allows two minutes. Application deadlines are unchanged.

## Coverage

- Windows key storage checks the owner and the directory chain, refuses reparse points, creates missing private folders and publishes a protected file atomically. Oversized edits leave the original intact. The native login fixture receives a synthetic key on stdin and checks redaction and session variable removal.
- Installer tests check the first ownership line, refusal of foreign files before download and invalid service text. No installation or external provider login runs.
- The report library checks Windows ACLs and accounts for the directory lock already present before read-only access. The worker fixture exercises revocation, per-helper consent, disappearing history and a large draft. The CLI test decodes UTF-8 explicitly. Two security report fixtures now use files owned by the account even under an elevated runner.

## Round 2 • Antigravity

- `test/support/private_worker_helper.dart:13` — Review suggested that a mixed-case session variable would evade the fixture's uppercase lookup. Checked the Dart SDK's `lib/io/platform.dart:183–187`. Windows Platform.environment uppercases the keys and supports case-insensitive lookup. The test passes a mixed-case key into a normal Dart map and reads it through the Windows process environment, so the existing check is effective.
- `lib/src/installers.dart:684` — Review questioned whether the directory pin creates missing parents. Verified that `flutter_app/windows/runner/history_file.cpp:135–163` creates each missing component and refuses reparse points. The existing writeOwn test passed on a new Windows fixture home. The key store explicitly creates missing folders first to set a protected DACL from creation.

## Round 3 • Antigravity

CLEAN after checking the SDK and native directory behavior.

## Validation

- [Windows core](https://github.com/maprisma/maprisma/actions/runs/52780204360) recorded 972 passes, 20 skips and 46 failures. Compared with [the previous run](https://github.com/maprisma/maprisma/actions/runs/52777216165), all 12 target failures and two security report failures cleared. An unrelated HTTP deadline test also passed this time. No newly failing names appeared.
- Linux passed 1,059 core tests with six skips, 874 Flutter tests with one skip, 1,462 Python tests with resource warnings, all 69 differential cases and the compiled release transport check. Formatting, core analysis and type checks passed. The combined command stopped at the 157 existing informational Flutter deprecations. Flutter analysis passed with nonfatal infos and the widget suite ran independently.
