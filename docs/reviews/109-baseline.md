# 109 · Baseline repairs

Antigravity reviewed the changes from the Windows handback in two read-only passes covering the Dart service, Python reference, Flutter views and tests.

## First round

1. **High** — `flutter_app/lib/test_shots.dart:141` created parents before checking for redirected Windows folders. A junction could leave an unwanted subfolder in its target.
   > Check the nearest existing ancestor and its parents before creating any directory. Check the resulting folder again and test the junction target stays empty.
2. **Medium** — `packages/maprisma_core/lib/src/tar_check.dart:39` introduced an option that older zstd installations may reject.
   > Removed that option. The archive header must already match zstd and only a pinned descriptor belonging to this process receives the link override. The installer continues to verify the checksum on that descriptor.
3. **Medium** — `flutter_app/lib/test_shots.dart:30` preferred HOME even when a Windows shell provided a Unix-style path.
   > Prefer a nonempty USERPROFILE on Windows and test conflicting values.
4. **Low** — `flutter_app/test/test_shots_test.dart:139` checked a nonexistent file on Windows instead of the directory targeted by the junction.
   > Assert that the actual target remains empty.

## Follow-up

Core and Python reference review CLEAN.
Graph helper extraction and the test for the combined model limit also reviewed CLEAN.

### Windows follow-up

1. **High** — `flutter_app/lib/test_shots.dart:145` could create a private subfolder beneath a shared parent. A second user might replace that folder.
   > Validate the existing path before creation. Reject untrusted owners and inherited permissions that could allow substitution. Exercise a nested path under a shared test folder.
2. **High** — `flutter_app/lib/test_shots.dart:216` considered specific file permissions only.
   > Include generic full access at every level and generic write access at the creation parent.

The native ACL checks require a Windows rerun. Linux tests exercise Unix permissions. The Linux runner toggle test applies only to GTK.

Final targeted recheck of the Windows permission masks CLEAN.
