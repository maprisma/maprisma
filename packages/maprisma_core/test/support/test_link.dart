import 'dart:io';
import 'package:path/path.dart' as p;

/// Exercise a real reparse point or additional file name without requiring
/// Developer Mode or the Windows symbolic-link privilege.
void createTestLink(String path, String target, {bool file = false}) {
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
      'FIXTURE_KIND': file ? 'HardLink' : 'Junction',
      'FIXTURE_PATH': p.normalize(path),
      'FIXTURE_TARGET': p.normalize(target),
    },
  );
  if (result.exitCode != 0) throw FileSystemException('${result.stderr}', path);
}
