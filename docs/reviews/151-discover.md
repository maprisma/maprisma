# 151 Discover tools and skills

## Round 1 (Antigravity, 2026-12-31, working tree against 4407d553)

Locations refer to the reviewed working tree.

1. **Major** `flutter_app/lib/mcp_catalog_view.dart:301` Moving the cursor silently cleared write approval and invalidated a completed test.
   > Fixed in c1a1c8de. Only a text or setup change resets the review. Moving the cursor preserves it.
2. **Major** `flutter_app/lib/main.dart:3551` Opening Discover could skip the Reports departure check. A previous Discover destination could also survive a page change.
   > Fixed in c1a1c8de. Check page departure and busy state before navigating and clear the destination on exit.
3. **Major** `flutter_app/lib/discover_view.dart:288` A hidden search field in a narrow window could consume Backspace and change the query.
   > Fixed in c1a1c8de. Exclude the hidden subtree from focus. Verified Backspace and Escape with a narrow Linux window.
4. **Minor** `flutter_app/lib/mcp_catalog_view.dart:421` and `flutter_app/lib/skills_web_view.dart:88` Changing a selection during a request could leave controls busy or clear a newer request's busy state.
   > Fixed in c1a1c8de. Reset busy state on a new selection and discard obsolete completions.
5. **Minor** `packages/maprisma_core/lib/src/core.dart:2485` A direct preview request could claim an agent would receive a new skill by linking an individual file before it existed.
   > Fixed in f68dfc87. Only accept explicit settings-list additions. Report these agents and actual readers of the destination.
6. **Minor** `flutter_app/lib/discover_view.dart:830` Undo or a refresh could leave stale agent details in the right pane.
   > Fixed in c1a1c8de. Reload details when the saved row changes.

## Round 2 (Antigravity, 2026-12-31, f68dfc87 plus GUI working tree)

**CLEAN**

Rechecked the six findings and the audit lookup from protocol through the worker to the UI.

## Round 3 (Antigravity, 2026-12-31, c1a1c8de)

**CLEAN**

Checked the final separation of the GitHub repository and skill identifier, and the localized Needs heading.

## Checks

- Protocol generation and contract tests, Dart analysis and targeted catalog and skill tests, format, Flutter analysis, widget tests and Python type checks.
- Built the Linux preview and checked the compiled transport and bundle. Tried the invoice example, read-only Filesystem setup, online searches, separate audit lookup and temporary download at a pinned revision in a disposable home. No installation or server test.
- Tested the packaged app at 1280 × 860 and 600 × 820. Both Escape and Backspace restored the query and 22 results from a skill. Widget tests cover enlarged text, delayed replies and partial directory failures.
- The broad core run had 15 failures and the Python run had 8 of 1,464. Every failing test passed separately with isolated fixtures, fresh caches or once competing processes stopped. The Flutter runner was interrupted late in the suite. Remaining tests passed in batches, including the final Discover changes. Flutter analysis reported 166 deprecation notices.
- The separate differential tool passed 68 of 69 cases across two batches. The subagent fixture still differs because Dart supplies `activity_instances`. Running the same fixture on 4407d553 produced identical Python and Dart outputs to those on this branch, including that difference.
- No live screen reader or unassisted user study was performed.

## Windows return (Antigravity, 2026-12-31, dec91098..55abb778)

**CLEAN**

Windows debug and release builds passed. Native testing covered 200% scaling, keyboard focus, a narrow layout, saved access, Undo and online previews. The return fixes Escape after pointer selection and checks desktop and Ollama controls on the platforms that provide them.

Linux verification finished on 2027-01-01. In the packaged preview at 600 × 820, clicking Filesystem and pressing Escape restored the invoices query and its single result. A second Escape returned to AI Map. Core tests passed (1,302 with 9 skipped), as did all 69 differential cases, compiled transport, bundle checks, Python tests (1,464) and type checking. Flutter analysis stopped on 166 deprecation notices. The separate Flutter run passed 997 tests with one skip.
