# 117 • Windows helpers

Compared the readiness branch with main and isolated this task against 442cc8b2. The Windows verification workflow remains separate from the candidate. No route, UI or native export changes.

## Round 1 • Antigravity

CLEAN. The initial [Windows run](https://github.com/maprisma/maprisma/actions/runs/52775438388) passed 88 of 89 cases. The remaining Smart Card preview correctly refused an elevated runner's group-owned Claude configuration. The fixture now uses the current account's private writer. Added Windows coverage for keeping secrets out of the tools cache and refusing embedded NULs before launching a server.

## Platform coverage

- The Windows MCP and usage readers share a kill-on-close job with separate pipes. The cumulative input bound stays below the Windows pipe capacity. An oversized server response stops the job. Windows tests check the process exits and exercise a pair of legal lines whose combined size exceeds the line limit.
- Windows prompt files use protected ACLs in the application state directory. Cleanup only considers owned, randomly named prompt files in folders pinned against junctions. Linux retains the runtime folder and mode checks.
- A compiled Windows fixture captures Smart Card arguments and standard input, including a helper that supplies its answer in a file. The redirected Windows terminal test checks delivery through stdin. Linux additionally tests that stdout is a TTY.

## Round 2 • Antigravity

- `test/prompt_input_test.dart:41–46` — Checking inherited grants alone would miss a broad explicit grant. New prompt directories now start with a protected ACL, while existing directory ACLs remain unchanged. The test checks the protected DACL and both allowed principals on the new folder and file.
- `test/mcp_tools_test.dart:55–75` — Invalid executable names could fail for the wrong reason. Use real Python and script paths, a marker file and a successful positive control. Invalid environment keys are rejected by entry validation.
- `test/smart_card_test.dart:1566,1839` — A Windows host without chmod could fail before reaching the assertions. Guard the remaining Unix permission calls in both affected suites.

## Round 3 • Antigravity

CLEAN. The [final focused Windows run](https://github.com/maprisma/maprisma/actions/runs/52776407644) passed all 91 cases covering Smart Cards, prompt input, MCP discovery and usage refresh. All 89 Linux-applicable cases passed.

## Linux validation

- The combined check stopped on a timing-sensitive Project Center ownership test. Two full core runs with two concurrent suites passed 1,058 tests with six skips. Flutter passed 874 tests with one skip. Formatting, core analysis and type checks passed. Flutter analysis reported 157 informational deprecations.
- The Python suite ran 1,462 tests with resource warnings. Four Dart parity checks encountered a partial edit. All five tests in the two affected modules passed on rerun against the finished code. All 69 differential cases and the compiled release transport check passed.

## Round 4 • Antigravity

CLEAN. The [first complete Windows run](https://github.com/maprisma/maprisma/actions/runs/52775904890) cleared all 13 target failures and exposed two Project Center assertions that assumed a direct user grant. The native writer uses the Windows OWNER RIGHTS principal. The assertion accepts this only when the current account owns the object and its DACL is protected. It still rejects any additional account other than LocalSystem. Both prompt placeholders passed in the [expanded 303-test run](https://github.com/maprisma/maprisma/actions/runs/52777180965), as did all nine Linux prompt-argument checks.

The [final Windows core run](https://github.com/maprisma/maprisma/actions/runs/52777216165) recorded 955 passes, 20 skips and 61 failures. Compared with [the previous baseline](https://github.com/maprisma/maprisma/actions/runs/52760708100), five Smart Card, four prompt input and four MCP tools failures disappeared. No new failing names appeared. Interactive desktop behavior still needs Windows verification.
