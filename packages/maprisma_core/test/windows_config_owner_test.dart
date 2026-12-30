@TestOn('windows')
library;

import 'dart:io';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/windows_config.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('private Windows files and backups keep the user as owner', () {
    final home = Directory(
      Platform.environment['LOCALAPPDATA']!,
    ).createTempSync('private-settings-');
    addTearDown(() => home.deleteSync(recursive: true));
    final folder = p.join(home.path, 'backup folder');
    createWindowsConfig(folder);
    final config = ConfigFiles(Posix(), home.path);
    final path = p.join(folder, 'model.ini');
    for (final value in ['first', 'replacement']) {
      config.write(path, value);
      expect(config.read(path), value);
      final result = Process.runSync(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          r'''
$ErrorActionPreference = 'Stop'
$user = [Security.Principal.WindowsIdentity]::GetCurrent().User
foreach ($path in @($env:FIXTURE_DIR,$env:FIXTURE_FILE)) {
  $acl = if ([IO.Directory]::Exists($path)) { [IO.Directory]::GetAccessControl($path) } else { [IO.File]::GetAccessControl($path) }
  if ($acl.GetOwner([Security.Principal.SecurityIdentifier]) -ne $user) { throw 'Incorrect owner' }
  if (!$acl.AreAccessRulesProtected) { throw 'ACL inherited' }
}
''',
        ],
        environment: {'FIXTURE_DIR': folder, 'FIXTURE_FILE': path},
      );
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }
  });
}
