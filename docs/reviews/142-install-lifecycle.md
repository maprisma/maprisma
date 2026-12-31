# 142 · Installation paths, maintenance and ownership

## Round 1 (Antigravity, 2026-12-31, commit 4cb81b11)

**CLEAN**. The review covered the change from c8d3ce66 through 4cb81b11, including action permissions, detection, registered agent versions, the maintenance review, staged provider replacement and refusal of conflicting records.

## Reference follow-up (Antigravity, 2026-12-31, commit 2dc7c9ab)

**CLEAN**. The first Python comparison exposed stale expectations for a duplicate installation, a similarly named mise package and a provider with an incomplete ownership record. The reference now checks the registered spec and active version, preserves identity through maintenance approval, and obtains the vLLM capability from its installer. Temporary fixtures exercise a genuine fresh installation separately from a duplicate and check that an unrelated update cannot be selected. The Python reference has a narrower inventory of shared mise installations than the shipped Dart core.

## Verification

- 69 focused Dart tests passed. Four Windows-specific cases were skipped on Linux. Core analysis passed. The focused Flutter checks passed, including three maintenance flows and a further map check for unsupported installs. All 13 protocol and language checks passed.
- A synthetic 13-profile matrix exercised all 17 agents. All 124 runnable plans out of 221 previews matched the exact commands delivered to a recording terminal. This included 24 updates and 48 repairs. The terminal did not run those commands. Offline mise accepted the dry run for version-specific repairs.
- A separate 56-case matrix exercised seven providers. A checksummed stand-in for KoboldCpp went through the actual extraction and switch process. Tests covered repeated repair, corruption, stale approval, a program starting during staging, custom paths and retention of the previous release, models, settings and service preferences.
- New verified installations are distinct from manual maintenance. A missing executable under an intact managed launcher is recoverable. A missing launcher, foreign ownership or ambiguous detection requires the original installer or package manager. Strata has its own update path. LM Studio and vLLM still require an external installer.
- Live vendor downloads, personal installations and Windows were outside these tests. No benchmark or inference was performed.

- The full Linux Flutter run passed 965 tests with one skip. Dart reported 1,216 passes, ten skips and 44 failures. All 31 failures outside the earlier baseline passed on retry. The earlier 13 failures concerned dictation, plugins, signed-out status and usage collectors.
- The initial 1,462-test Python run had eight failures. Three installation differences were fixed above. A temporary free-space mismatch passed on retry. The three desktop usage tests passed in a clean profile. One earlier item-details comparison remained open. The follow-up ran 13 agent action checks, 19 provider checks and 15 update and system checks successfully. Offline type checking passed.
