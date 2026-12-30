import 'dart:io';
import 'package:path/path.dart' as p;

/// Junctions and hard links work without special privileges. A symbolic
/// file link requires Windows Developer Mode or link creation privileges.
void createTestLink(
  String path,
  String target, {
  bool file = false,
  bool symbolic = false,
}) {
  if (!Platform.isWindows) {
    Link(path).createSync(target);
    return;
  }
  final result = Process.runSync(
    'powershell.exe',
    [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r"$ErrorActionPreference='Stop'; New-Item -ItemType $env:FIXTURE_KIND -Path $env:FIXTURE_PATH -Target $env:FIXTURE_TARGET | Out-Null",
    ],
    environment: {
      'FIXTURE_KIND': symbolic
          ? 'SymbolicLink'
          : file
          ? 'HardLink'
          : 'Junction',
      'FIXTURE_PATH': p.normalize(path),
      'FIXTURE_TARGET': p.normalize(target),
    },
  );
  if (result.exitCode != 0) throw FileSystemException('${result.stderr}', path);
}
