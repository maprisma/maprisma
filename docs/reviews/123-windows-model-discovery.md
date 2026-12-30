# 123 • Windows model discovery and browser transport

## Antigravity round 1

- Major, `packages/maprisma_core/lib/src/existing_ai.dart:1010`. Windows and Program Files could consume the entry budget before nested models in the profile were visited. Normalize the profile, visit it first and defer system trees. The worker fixture now places a model four levels below the profile.
- Major, `packages/maprisma_core/lib/src/system_map.dart:1118`. A single inaccessible drive could discard valid results. Retain discoveries from readable drives, flag a partial result and keep per-drive notices. Refuse an empty result when a drive failed.
- Minor, `packages/maprisma_core/lib/src/existing_ai.dart:50`. Multiplying a raw Windows timestamp by 100 overflowed signed nanoseconds. Use the existing Unix epoch conversion and verify a new settings file has a positive timestamp.

## Test adjustments

- Curl ignores the version option in a configuration file. Pass it on the command line and exercise configuration input through stdin. The live test uses the real HTTPS reader and requests repository and file metadata only.
- Junction targets created by PowerShell can expand the short Windows temporary path. Use the resolved temporary path on both sides of the skill folder comparison.

## Antigravity rounds 2 and 3

- Major, `packages/maprisma_core/lib/src/system_map.dart:1119`. A partial scan with no matches and an incremental refresh of one failed new mount still discarded hardware results. Only fail an explicit search when all targeted drives failed. Return partial maps with notices and keep the completion flag false for empty partial scans.
- Round 3 was CLEAN.

## Windows verification

- The deeper worker fixture exposed another budget issue in two Windows runs. Deferring system folders alone left other drive trees ahead of the profile's model repositories. A priority queue now processes those repositories first, within the same depth, time, entry and result budgets.
- [Windows model tests](https://github.com/maprisma/maprisma/actions/runs/52823201284) passed all 28 cases. The real worker found a nested GGUF, the cache round-tripped, the selected folder was applied to temporary settings and changed weights were rejected. Native curl queried Qwen3 and its file tree, with one recommendation. No weights were downloaded.
- [Windows screenshots](https://github.com/maprisma/maprisma/actions/runs/52822551349) passed all 13 cases. The earlier core step in that run failed only the nested model test resolved above.
- [Windows fixture and worker checks](https://github.com/maprisma/maprisma/actions/runs/52823432377) passed 83 tests with 15 skips, including directory timestamps without touch, schedules, model identity, usage refresh and skill junctions.

## Antigravity rounds 4 and 5

- Minor, `packages/maprisma_core/lib/src/existing_ai.dart:1055`. Non-model descendants of a deferred tree were promoted ahead of sibling trees. Keep them in their parent's queue.
- Minor, `packages/maprisma_core/lib/src/existing_ai.dart:1046`. Match hidden model directories case-insensitively. The real worker test now uses mixed case.
- Round 5 was CLEAN.

## Linux checks

- Core analysis and formatting passed. The full run passed 1,061 tests with six skips. After the scan-order and fixture adjustments, 93 related tests and four activity reader tests passed.
- All 69 differential cases, compiled transport validation and type checks passed. The 1,462-test Python suite reported two parity differences when the temporary volume's free space changed across a GiB boundary. Both passed on a different temporary volume. The reference suite emitted resource warnings.
- The combined check stopped at the existing 157 Flutter deprecated-member infos. Analysis passed with nonfatal infos.
- Flutter passed 874 tests with one skip. The Linux preview build and bundle audit passed.

## Final Windows comparison

[Final focused verification](https://github.com/maprisma/maprisma/actions/runs/52823709395) passed 32 tests with one skip. The app and package files match the candidate. This includes the mixed-case nested model directory, the real refresh worker and cache, configuration changes in a temporary profile, native curl and live Qwen3 metadata. Standard-account desktop interaction with installed providers remains on handoff 31.
