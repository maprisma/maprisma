import 'dart:io';

// A shared Windows TEMP can permit other accounts to replace descendants.
// Exercise the same ancestor checks as the default Pictures destination.
Directory screenshotHome(String prefix) {
  final parent = Platform.isWindows
      ? Directory(Platform.environment['USERPROFILE']!)
      : Directory.systemTemp;
  return parent.createTempSync(prefix);
}

void createShotLink(String path, String target) {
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
      r"$ErrorActionPreference='Stop'; New-Item -ItemType Junction -Path $env:FIXTURE_PATH -Target $env:FIXTURE_TARGET | Out-Null",
    ],
    environment: {'FIXTURE_PATH': path, 'FIXTURE_TARGET': target},
  );
  if (result.exitCode != 0) throw FileSystemException('${result.stderr}', path);
}
