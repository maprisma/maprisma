import 'dart:io';
import 'package:test/test.dart' show markTestSkipped;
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

/// Returns false only when Windows denies the symbolic-link privilege.
/// A junction cannot test whether a regular file would be followed.
bool createTestFileSymlink(String path, String target) {
  if (!Platform.isWindows) {
    Link(path).createSync(target);
    return true;
  }
  final result = Process.runSync(
    'powershell.exe',
    [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r'''
$ErrorActionPreference = 'Stop'
Add-Type -Name FileLink -Namespace Fixture -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("kernel32.dll", CharSet=System.Runtime.InteropServices.CharSet.Unicode, SetLastError=true)]
public static extern byte CreateSymbolicLink(string link, string target, int flags);
'@
if ([Fixture.FileLink]::CreateSymbolicLink($env:FIXTURE_PATH, $env:FIXTURE_TARGET, 2)) { exit 0 }
exit [Runtime.InteropServices.Marshal]::GetLastWin32Error()
''',
    ],
    environment: {
      'FIXTURE_PATH': p.normalize(path),
      'FIXTURE_TARGET': p.normalize(target),
    },
  );
  if (result.exitCode == 1314) return false;
  if (result.exitCode != 0 || !File(path).existsSync()) {
    throw FileSystemException(
      'Cannot create file link (${result.exitCode}): ${result.stderr}',
      path,
    );
  }
  return true;
}

/// Some tests require an actual file symlink. Report the missing privilege
/// explicitly while still failing on all other filesystem errors.
bool fixtureSymlink(String path, String target) {
  try {
    Link(path).createSync(target);
    return true;
  } on FileSystemException catch (error) {
    if (!Platform.isWindows || error.osError?.errorCode != 1314) rethrow;
    markTestSkipped('Windows symbolic-link privilege unavailable');
    return false;
  }
}
