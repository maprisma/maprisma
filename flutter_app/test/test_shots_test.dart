import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/test_shots.dart';

import 'support/screenshot_home.dart';

void main() {
  test(
    'window pictures: Pictures/Maprisma, dated, never overwritten',
    () async {
      final home = screenshotHome('shots-home');
      addTearDown(() => home.deleteSync(recursive: true));
      final shots = WindowShots.fromEnvironment({'HOME': home.path});
      final time = DateTime(2026, 11, 1, 8, 26, 31);
      final first = await shots.save(Uint8List.fromList([1]), time);
      final second = await shots.save(Uint8List.fromList([2]), time);
      expect(
        first,
        '${home.path}/Pictures/Maprisma/maprisma-2026-11-01-08-26-31.png',
      );
      expect(second, endsWith('-08-26-31-2.png'));
    },
  );

  test('a note goes next to its picture; no note, no file', () async {
    final home = screenshotHome('shots-home');
    addTearDown(() => home.deleteSync(recursive: true));
    final shots = WindowShots('${home.path}/shots');
    final picture = await shots.save(
      Uint8List.fromList([1]),
      DateTime(2026, 11, 1, 8, 26, 31),
    );
    await shots.note(picture, '  ');
    expect(File(picture.replaceAll('.png', '.txt')).existsSync(), isFalse);
    await shots.note(picture, ' The header is cut off ');
    expect(
      File(picture.replaceAll('.png', '.txt')).readAsStringSync(),
      'The header is cut off\n',
    );
  });

  test(
    'a chosen folder is used; one that cannot be written loses nothing',
    () async {
      final home = screenshotHome('shots-home');
      addTearDown(() => home.deleteSync(recursive: true));
      final shots = WindowShots('${home.path}/default');
      final time = DateTime(2026, 11, 1, 8, 26, 31);
      final png = Uint8List.fromList([1]);
      expect(
        await shots.saveTo('${home.path}/mine', png, time),
        startsWith('${home.path}/mine/'),
      );
      File('${home.path}/a-file').writeAsStringSync('');
      expect(
        await shots.saveTo('${home.path}/a-file', png, time),
        startsWith('${home.path}/default/'),
      );
      expect(
        await shots.saveTo(null, png, time),
        startsWith('${home.path}/default/'),
      );
    },
  );

  test('the folder is private (0700), each file 0600', () async {
    final home = screenshotHome('shots-home');
    addTearDown(() => home.deleteSync(recursive: true));
    final shots = WindowShots('${home.path}/Pictures/Maprisma');
    final picture = await shots.save(
      Uint8List.fromList([1, 2, 3]),
      DateTime(2026, 11, 1, 8, 26, 31),
    );
    await shots.note(picture, 'cut off');
    expectPrivateAccess(shots.folder, 0x1c0);
    expectPrivateAccess(picture, 0x180);
    expectPrivateAccess(picture.replaceAll('.png', '.txt'), 0x180);
    expect(File(picture).readAsBytesSync(), [1, 2, 3]);
  });

  test('a link or a file in the folder\'s place, or a folder others may '
      'write to, is refused', () async {
    final home = screenshotHome('shots-home');
    addTearDown(() => home.deleteSync(recursive: true));
    final png = Uint8List.fromList([1]), time = DateTime(2026, 11, 1);
    Directory('${home.path}/real').createSync();
    Link('${home.path}/link').createSync('${home.path}/real');
    await expectLater(
      WindowShots('${home.path}/link').save(png, time),
      throwsA(isA<FileSystemException>()),
    );
    if (Platform.isWindows) {
      await expectLater(
        WindowShots('${home.path}/link/subfolder/shots').save(png, time),
        throwsA(isA<FileSystemException>()),
      );
    }
    expect(Directory('${home.path}/real').listSync(), isEmpty);
    File('${home.path}/file').writeAsStringSync('');
    await expectLater(
      WindowShots('${home.path}/file').save(png, time),
      throwsA(isA<FileSystemException>()),
    );
    final open = Directory('${home.path}/open')..createSync();
    if (Platform.isWindows) {
      expect(
        Process.runSync('icacls', [
          open.path,
          '/grant',
          '*S-1-1-0:(OI)(CI)M',
        ]).exitCode,
        0,
      );
    } else {
      Process.runSync('chmod', ['777', open.path]);
    }
    await expectLater(
      WindowShots(open.path).save(png, time),
      throwsA(isA<FileSystemException>()),
    );
    if (Platform.isWindows) {
      await expectLater(
        WindowShots('${open.path}/sub/shots').save(png, time),
        throwsA(isA<FileSystemException>()),
      );
    }
    expect(open.listSync(), isEmpty);
  });

  test(
    'Windows refuses inherited access for other screenshot readers',
    () async {
      final home = screenshotHome('shots-home');
      addTearDown(() => home.deleteSync(recursive: true));
      final shots = WindowShots('${home.path}/shots');
      final time = DateTime(2026, 11, 1);
      shots.pathFor(time);
      final folder = Directory(shots.folder).resolveSymbolicLinksSync();
      // This grant does not allow changes to the folder itself. It would
      // allow everyone to read each new screenshot file.
      final grant = Process.runSync('icacls.exe', [
        folder,
        '/grant',
        '*S-1-1-0:(OI)(IO)R',
      ]);
      expect(grant.exitCode, 0, reason: grant.stderr.toString());
      await expectLater(
        shots.save(Uint8List.fromList([1]), time),
        throwsA(isA<FileSystemException>()),
      );
      expect(Directory(folder).listSync(), isEmpty);
    },
    testOn: 'windows',
  );

  test('a name with a picture, a note or a dangling link is taken', () async {
    final home = screenshotHome('shots-home');
    addTearDown(() => home.deleteSync(recursive: true));
    final shots = WindowShots('${home.path}/shots');
    final time = DateTime(2026, 11, 1, 8, 26, 31);
    // Let the screenshot writer set up its private directory.
    shots.pathFor(time);
    File(
      '${shots.folder}/maprisma-2026-11-01-08-26-31.txt',
    ).writeAsStringSync('old');
    final collision = '${shots.folder}/maprisma-2026-11-01-08-26-31-2.png';
    if (Platform.isWindows) {
      // Windows directory junctions require an existing target.
      Directory('${home.path}/target').createSync();
      Link(collision).createSync('${home.path}/target');
    } else {
      Link(collision).createSync('${home.path}/nowhere');
    }
    final path = await shots.save(Uint8List.fromList([1]), time);
    expect(path, endsWith('-08-26-31-3.png'));
    if (Platform.isWindows) {
      expect(Directory('${home.path}/target').listSync(), isEmpty);
    } else {
      expect(File('${home.path}/nowhere').existsSync(), isFalse);
    }
    expect(
      File(
        '${shots.folder}/maprisma-2026-11-01-08-26-31.txt',
      ).readAsStringSync(),
      'old',
    );
  });

  test('a note is never written over an existing one and is bounded', () async {
    final home = screenshotHome('shots-home');
    addTearDown(() => home.deleteSync(recursive: true));
    final shots = WindowShots('${home.path}/shots');
    final picture = await shots.save(
      Uint8List.fromList([1]),
      DateTime(2026, 11, 1, 8, 26, 31),
    );
    final note = File(picture.replaceAll('.png', '.txt'));
    await shots.note(picture, 'x' * (screenshotNoteLimit + 50));
    expect(note.readAsStringSync().length, screenshotNoteLimit + 1);
    await expectLater(
      shots.note(picture, 'second'),
      throwsA(isA<FileSystemException>()),
    );
    expect(note.readAsStringSync(), startsWith('xxx'));
  });

  test('a write that fails leaves nothing half-written', () async {
    final home = screenshotHome('shots-home');
    addTearDown(() => home.deleteSync(recursive: true));
    addTearDown(() => debugFailWriteAfter = null);
    final shots = WindowShots('${home.path}/shots');
    debugFailWriteAfter = 2;
    await expectLater(
      shots.save(Uint8List.fromList([1, 2, 3, 4]), DateTime(2026, 11, 1)),
      throwsA(isA<FileSystemException>()),
    );
    expect(Directory(shots.folder).listSync(), isEmpty);
  });

  test('the pictures folder: user-dirs.dirs read safely, else ~/Pictures', () {
    final home = screenshotHome('shots-home');
    addTearDown(() => home.deleteSync(recursive: true));
    final env = {'HOME': home.path};
    expect(
      WindowShots.fromEnvironment(env).folder,
      '${home.path}/Pictures/Maprisma',
    );
    if (Platform.isWindows) {
      expect(
        WindowShots.fromEnvironment({
          'USERPROFILE': home.path,
          'HOME': '/msys/profile',
        }).folder,
        '${home.path}/Pictures/Maprisma',
      );
      return;
    }
    final config = Directory('${home.path}/.config')..createSync();
    final dirs = File('${config.path}/user-dirs.dirs');
    dirs.writeAsStringSync('XDG_PICTURES_DIR="\$HOME/Bilder"\n');
    expect(
      WindowShots.fromEnvironment(env).folder,
      '${home.path}/Bilder/Maprisma',
    );
    dirs.writeAsStringSync('XDG_PICTURES_DIR="\$HOME/"\n');
    expect(
      WindowShots.fromEnvironment(env).folder,
      '${home.path}/Pictures/Maprisma',
    );
    dirs.writeAsStringSync('XDG_PICTURES_DIR="relative"\n');
    expect(
      WindowShots.fromEnvironment(env).folder,
      '${home.path}/Pictures/Maprisma',
    );
    // A link in its place is not followed.
    File(
      '${home.path}/other',
    ).writeAsStringSync('XDG_PICTURES_DIR="/elsewhere"\n');
    dirs.deleteSync();
    Link(dirs.path).createSync('${home.path}/other');
    expect(
      WindowShots.fromEnvironment(env).folder,
      '${home.path}/Pictures/Maprisma',
    );
  });

  late Directory run;
  setUp(() => run = Directory.systemTemp.createTempSync('maprisma-shots-'));
  tearDown(() => run.deleteSync(recursive: true));

  test('only a recorded test has screenshots', () {
    expect(TestShots.fromEnvironment({}), isNull);
    expect(TestShots.fromEnvironment({'MAPRISMA_RECORD_PROTOCOL': ''}), isNull);
    expect(
      TestShots.fromEnvironment({
        'MAPRISMA_RECORD_PROTOCOL': '/a/protocol.jsonl',
      })!.folder,
      '/a/shots',
    );
  });

  test('pictures get the time as name and never overwrite', () async {
    final shots = TestShots('${run.path}/protocol.jsonl');
    final time = DateTime(2026, 10, 31, 8, 26, 31);
    final first = await shots.save(Uint8List.fromList([1]), time);
    final second = await shots.save(Uint8List.fromList([2]), time);
    expect(first.split('/').last, '08-26-31.png');
    expect(second.split('/').last, '08-26-31-2.png');
    expect(File(first).readAsBytesSync(), [1]);
  });

  test('the protocol gets the file and the note', () async {
    final protocol = '${run.path}/protocol.jsonl';
    File(protocol).writeAsStringSync('{"method":"app.snapshot"}\n');
    final shots = TestShots(protocol);
    final time = DateTime(2026, 10, 31, 8, 26, 31);
    await shots.record('${shots.folder}/08-26-31.png', 'white bar', time);
    final line = jsonDecode(File(protocol).readAsLinesSync().last);
    expect(line['method'], 'test.shot');
    expect(line['params'], {'file': 'shots/08-26-31.png', 'note': 'white bar'});
    expect(line['time'], time.toIso8601String());
  });
}

/// Check the permissions the host actually enforces on the stored data.
void expectPrivateAccess(String path, int unixMode) {
  if (!Platform.isWindows) {
    expect(FileStat.statSync(path).mode & 0x1ff, unixMode);
    return;
  }
  final result = Process.runSync(
    'powershell.exe',
    [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r'''$ErrorActionPreference = 'Stop'
$path = $env:MAPRISMA_TEST_ACL_PATH
$acl = if ([IO.Directory]::Exists($path)) { [IO.Directory]::GetAccessControl($path) } else { [IO.File]::GetAccessControl($path) }
$sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
if ([IO.Directory]::Exists($path) -and (!$acl.AreAccessRulesProtected -or $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $sid)) { throw 'Incorrect directory owner or inherited permissions' }
$rules = $acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier])
$owners = @($rules | Where-Object AccessControlType -eq Allow | ForEach-Object { $_.IdentityReference.Value })
if ($owners -notcontains $sid -or ($owners | Where-Object { $_ -notin @($sid, 'S-1-5-18') })) { exit 1 }
''',
    ],
    environment: {'MAPRISMA_TEST_ACL_PATH': path},
  );
  expect(
    result.exitCode,
    0,
    reason: 'Unexpected ACL on $path: ${result.stderr}',
  );
}
