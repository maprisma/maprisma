import 'dart:io';
import 'support/test_link.dart';
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/scan_files.dart' show headEntries;
import 'package:maprisma_core/src/skill_plans.dart' show SkillPlans;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// SkillPlans.reach (AI Agents Map review of 2.4.1, same class here): the
/// folders an agent reads are listed at most maxSkills names deep (never the
/// whole folder first), and a link that is not a readable link any more is
/// skipped instead of ending the whole look (also inside real()).
void main() {
  late Directory home;
  late CoreService core;
  setUp(() {
    home =
        (Platform.isWindows
                ? Directory(Directory.systemTemp.resolveSymbolicLinksSync())
                : Directory.systemTemp)
            .createTempSync('skill-reach');
    core = CoreService(
      environment: {
        'HOME': home.path,
        'PATH': '/usr/bin:/bin',
        'MAPRISMA_DESKTOP': 'generic',
        'LANG': 'C.UTF-8',
      },
    );
  });
  tearDown(() => home.deleteSync(recursive: true));

  String ownDir() {
    final own = core.skills.ownDir('claude');
    if (own == null) markTestSkipped('claude has no own skills folder here');
    return core.skills.expand(own!);
  }

  test('a link into the set is found in the agent\'s own folder', () {
    final own = ownDir();
    final set = Directory(p.join(home.path, 'set', 'one'))
      ..createSync(recursive: true);
    Directory(own).createSync(recursive: true);
    createTestLink(p.join(own, 'one'), set.path);
    final (_, _, links) = core.skills.reach('claude', p.join(home.path, 'set'));
    expect(links.map((l) => l.$1), [p.join(own, 'one')]);
  });

  test('a crowded folder is read only maxSkills names deep', () {
    final own = ownDir();
    final set = Directory(p.join(home.path, 'set'))..createSync();
    Directory(own).createSync(recursive: true);
    for (var i = 0; i < SkillPlans.maxSkills + 50; i++) {
      Directory(p.join(set.path, 's$i')).createSync();
      if (!Platform.isWindows) {
        createTestLink(p.join(own, 's$i'), p.join(set.path, 's$i'));
      }
    }
    if (Platform.isWindows) {
      final result = Process.runSync(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          r"$ErrorActionPreference='Stop'; Get-ChildItem -LiteralPath $env:FIXTURE_TARGET | ForEach-Object { New-Item -ItemType Junction -Path (Join-Path $env:FIXTURE_PATH $_.Name) -Target $_.FullName | Out-Null }",
        ],
        environment: {'FIXTURE_PATH': own, 'FIXTURE_TARGET': set.path},
      );
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }
    final (_, _, links) = core.skills.reach('claude', set.path);
    expect(links.length, SkillPlans.maxSkills);
  });

  test('a folder that cannot be read gives nothing, not an error', () {
    final own = ownDir();
    File(own)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('not a folder');
    final (through, _, links) = core.skills.reach(
      'claude',
      p.join(home.path, 'set'),
    );
    expect(links, isEmpty);
    expect(through, isEmpty);
  });

  test('an own folder that is itself a link is read where it points', () {
    final own = ownDir();
    final real = Directory(p.join(home.path, 'real-own'))..createSync();
    final set = Directory(p.join(home.path, 'set', 'one'))
      ..createSync(recursive: true);
    createTestLink(p.join(real.path, 'one'), set.path);
    Directory(p.dirname(own)).createSync(recursive: true);
    createTestLink(own, real.path);
    final (_, _, links) = core.skills.reach('claude', p.join(home.path, 'set'));
    expect(links.map((l) => l.$1), [p.join(own, 'one')]);
  });

  test('an unreadable folder gives nothing; headEntries says so', () {
    final own = ownDir();
    final dir = Directory(own)..createSync(recursive: true);
    if (Platform.isWindows) {
      // Deny only directory enumeration so the test can restore access.
      final sid = Process.runSync('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        '[System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value',
      ]);
      expect(sid.exitCode, 0, reason: sid.stderr.toString());
      final account = '*${sid.stdout.toString().trim()}';
      final denied = Process.runSync('icacls.exe', [
        dir.path,
        '/deny',
        '$account:(RD)',
      ]);
      expect(denied.exitCode, 0, reason: denied.stderr.toString());
      addTearDown(() {
        final reset = Process.runSync('icacls.exe', [
          dir.path,
          '/remove:d',
          account,
        ]);
        expect(reset.exitCode, 0, reason: reset.stderr.toString());
      });
    } else {
      Process.runSync('chmod', ['000', dir.path]);
      addTearDown(() => Process.runSync('chmod', ['700', dir.path]));
      if (Process.runSync('id', ['-u']).stdout.toString().trim() == '0') {
        markTestSkipped('root reads every folder');
        return;
      }
    }
    final (through, _, links) = core.skills.reach(
      'claude',
      p.join(home.path, 'set'),
    );
    expect(links, isEmpty);
    expect(through, isEmpty);
    expect(
      () => headEntries(dir.path, 10),
      throwsA(isA<FileSystemException>()),
    );
  });
}
