@TestOn('windows')
library;

import 'dart:io';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/features/windows_history_io.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/windows_config.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('history can reread its own writes', () {
    final home = Directory.systemTemp.createTempSync('history-ownership-');
    addTearDown(() => home.deleteSync(recursive: true));
    final io = WindowsHistoryIo();
    final own = p.join(home.path, 'day.jsonl');
    for (final bytes in [
      [1, 2],
      [3, 4],
    ]) {
      io.atomicWrite(own, bytes);
      expect(io.readRegular(own, 8), bytes);
    }
  });

  test('history refuses to read or replace files owned by another principal', () {
    final home = Directory.systemTemp.createTempSync('history-other-owner-');
    addTearDown(() => home.deleteSync(recursive: true));
    final io = WindowsHistoryIo();
    final ordinary = File(p.join(home.path, 'ordinary.jsonl'))
      ..writeAsBytesSync([5]);
    final result = Process.runSync(
      'powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r'''
$ErrorActionPreference = 'Stop'
$user = [Security.Principal.WindowsIdentity]::GetCurrent().User
$owner = [IO.File]::GetAccessControl($env:FIXTURE_FILE).GetOwner([Security.Principal.SecurityIdentifier])
if ($user -ne $owner) { exit 10 }
''',
      ],
      environment: {'FIXTURE_FILE': ordinary.path},
    );
    expect(result.exitCode, anyOf(0, 10), reason: result.stderr.toString());
    if (result.exitCode == 10) {
      expect(
        () => io.readRegular(ordinary.path, 8),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        () => io.atomicWrite(ordinary.path, [6]),
        throwsA(isA<FileSystemException>()),
      );
      expect(ordinary.readAsBytesSync(), [5]);
    } else {
      markTestSkipped(
        'This account creates user-owned files. The elevated Windows runner covers group ownership.',
      );
    }
  });

  test(
    'private Windows directories and replacement files keep the user as owner',
    () {
      final home = Directory.systemTemp.createTempSync('private-settings-');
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
    },
  );
}
