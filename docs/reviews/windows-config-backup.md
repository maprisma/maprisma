# Windows configuration backup and undo

Antigravity reviewed the Windows configuration writer and restoration paths.

- The first review questioned creation of missing parent directories in
  `flutter_app/windows/runner/history_file.cpp:101`. The directory walk creates
  and pins each missing component. The regression test now covers a new file
  beneath a missing parent and its subsequent removal by Undo.
- The size limit in `packages/maprisma_core/lib/src/connect_apply.dart:137`
  used a case-sensitive filename check on Windows. The same normalized basename
  now selects both the credential exclusion and the larger Claude config limit.

The second review found both items **CLEAN**. The Windows x64 build passed,
as did all 38 change-history and history-import tests under a standard account.
