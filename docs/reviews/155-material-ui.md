# 155 Material UI migration

## Round 1 (Antigravity, read-only, 2027-01-01)

CLEAN

Reviewed the desktop changes against `f5b95cbc` and the shared kit changes from
`e41bb21` to `63ee2ae`. Checked the Material imports, localization delegates,
skin and theme extensions, terminal and window dependencies, tests, lockfiles
and packaging. The app and kit now use the same Material types. The embedded
terminal uses Flutter widget primitives and needs no compatibility bridge.

## Round 2 (Antigravity, read-only, 2027-01-01)

CLEAN

Seven tests initially failed after migration. The tests now locate snapshots
inside `MapStaticCache` and check excluded-semantics tooltip messages directly
on the Material widget. The accessibility and interaction checks remain intact.
All 46 tests in the four affected files passed, followed by 103 related widget
tests and eight protocol tests selected by `tools/test-changed`.

## Round 3 (Antigravity, read-only, 2027-01-01, base 229d57eb)

CLEAN

Reviewed the desktop lockfile update. All three Git references in the app
and core locks move together from `63ee2ae` to
`936628c20ab09c5cd401dd02c24c3deb33927642`. No other dependency changed.
Both projects resolved with `--enforce-lockfile` from an empty Pub cache.
