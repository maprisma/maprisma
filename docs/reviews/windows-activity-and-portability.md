## Windows activity and desktop portability review

Antigravity reviewed the Windows calendar conversion, file handle checks and
interactive console startup. The follow-up checks ran on Windows x64.

- In `windows_project_scheduler.dart`, unsupported calendar combinations could
  silently discard the month filter. The conversion now rejects unsupported
  combinations and validates the numeric fields before creating triggers.
- In `windows_scan_files.dart`, the metadata lookup ignored the caller's follow
  flag. The native open now receives that flag. Checked reads still pin the
  file handle and refuse reparse points.
- In `windows_terminal.cpp`, the reviewer questioned setting
  `STARTF_USESTDHANDLES` with null handles for an interactive child.
  Testing both configurations with a redirected parent showed that removing
  the flag lost the ConPTY input. The retained configuration passed input,
  output, resize and exit-code checks.

The packaged worker returned 17 nodes and reported working instances of Codex
and AGY. Windows Task Scheduler registration and removal, report CRUD and
Codex child-session discovery passed the portability smoke test. The complete
core, Flutter and Python suites still report failures on Windows.

### Windows release follow-up

AGY identified failures in batch-wrapper startup, environment lookup, terminal
draining, file-error handling and scheduled jobs. Windows now resolves the
system tools through Win32, passes the configured search path to child
processes, and starts batch wrappers with the command interpreter. External
consoles and embedded ConPTY sessions have separate standard-handle setup.
A failed checked read propagates to the SQLite or subagent reader. Windows
bundles the SQLite implementation used for reports and process metrics.

Activity discovery checks process ownership and the actual npm bin entry.
Marked terminal probes join a per-worker job so an observer in another process
can exclude the whole tree. Simultaneous probes passed in workers with
different parent jobs. AGY's final re-review marked the job isolation fix CLEAN.
Windows reports that Claude project discovery is
unavailable when it cannot identify the working directory.

The Windows x64 release build and core static analysis passed. The native
smoke test covers wrapper arguments and exit codes, ConPTY output, process
ownership, custom npm entry points, cross-process probe filtering, file read
errors, task registration, saved reports and child-session discovery. A
separate external-console test verified all three standard handles.

Release validation is still open. On the Windows host, the same 573 core tests
failed in the original branch checkout and the patched tree. The Flutter run
had 123 failures, including one welcome-page test that passed on its own. The
clean original checkout had 122 Flutter failures. The Python reference suite
reported 16 failures and 400 errors, including missing POSIX facilities.
