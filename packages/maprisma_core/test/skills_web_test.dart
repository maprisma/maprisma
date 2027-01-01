import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/core.dart' show CoreService;
import 'package:maprisma_core/src/core_tasks.dart' show encodePlan;
import 'package:maprisma_core/src/plan_worker.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/skills_web.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'support/private_access.dart';

const _commit = 'c0ffee00c0ffee00c0ffee00c0ffee00c0ffee00';
final _skillMd = utf8.encode('---\nname: pdf\ndescription: Reads PDFs.\n---\n');
final _runSh = utf8.encode('echo hi\n');
final _tree = {
  'tree': [
    {
      'path': 'skills/pdf/SKILL.md',
      'type': 'blob',
      'mode': '100644',
      'size': _skillMd.length,
      'sha': gitBlobId(_skillMd),
    },
    {
      'path': 'skills/pdf/scripts/run.sh',
      'type': 'blob',
      'mode': '100755',
      'size': _runSh.length,
      'sha': gitBlobId(_runSh),
    },
    {'path': 'skills/pdf/link', 'type': 'blob', 'mode': '120000', 'size': 4},
  ],
};

final _urls = <String>[];
List<int>? _servedRunSh;

Future<List<int>> _get(String url, int limit, String accept) async {
  _urls.add(url);
  if (url == commitUrl('someone/skills')) return utf8.encode('$_commit\n');
  if (url.startsWith('https://api.github.com/repos/someone/skills/')) {
    return utf8.encode(jsonEncode(_tree));
  }
  if (url.endsWith('/skills/pdf/SKILL.md')) return _skillMd;
  if (url.endsWith('/skills/pdf/scripts/run.sh')) return _servedRunSh ?? _runSh;
  throw StateError('not expected: $url');
}

void main() {
  late Directory home;
  late String staging;
  final posix = Posix();
  setUp(() {
    _urls.clear();
    _servedRunSh = null;
    home = Directory.systemTemp.createTempSync('maprisma-skills-web-');
    staging = p.join(home.path, '.cache/maprisma/skill-staging');
  });
  tearDown(() => home.deleteSync(recursive: true));

  Future<(Plan, Map<String, dynamic>)> fetched() async {
    final result = await fetchSkill(
      'someone/skills',
      'pdf',
      staging,
      posix,
      get: _get,
    );
    final target = p.join(home.path, '.agents/skills/pdf');
    return (
      Plan(
        '',
        '',
        'pdf',
        filesStaged: [
          for (final f in result['files'] as List)
            (
              p.join(target, f[0] as String),
              f[1] as String,
              f[2] as String,
              f[3] as bool,
            ),
        ],
      ),
      result,
    );
  }

  Map<String, Object> blob(String path, int size) => {
    'path': path,
    'type': 'blob',
    'mode': '100644',
    'size': size,
    'sha': gitBlobId(_skillMd),
  };

  Future<Map<String, dynamic>> snapshot(List<Map<String, Object>> entries) =>
      fetchSkill(
        'someone/skills',
        'pdf',
        staging,
        posix,
        get: (url, limit, accept) async {
          if (url.contains('/git/trees/')) {
            return utf8.encode(jsonEncode({'tree': entries}));
          }
          return _get(url, limit, accept);
        },
      );

  test(
    'duplicate skill slugs fail before downloading in either order',
    () async {
      for (final second in ['other', 'nested/other']) {
        final entries = [
          blob('first/pdf/SKILL.md', 1),
          blob('$second/pdf/SKILL.md', 1),
        ];
        for (final order in [entries, entries.reversed.toList()]) {
          await expectLater(snapshot(order), throwsFormatException);
        }
      }
      expect(_urls, everyElement(commitUrl('someone/skills')));
    },
  );

  test('rejects negative and oversized files and enforces the total limit', () {
    for (final size in [-1, maxFile + 1]) {
      expect(
        () => skillFiles({
          'tree': [blob('pdf/SKILL.md', size)],
        }, 'pdf'),
        throwsFormatException,
      );
    }
    final entries = [
      blob('pdf/SKILL.md', maxFile),
      for (var i = 1; i < maxTotal ~/ maxFile; i++) blob('pdf/$i', maxFile),
    ];
    expect(skillFiles({'tree': entries}, 'pdf').$2, hasLength(entries.length));
    entries.add(blob('pdf/extra', 1));
    expect(() => skillFiles({'tree': entries}, 'pdf'), throwsFormatException);
  });

  test(
    'checks exact size even for a correct blob, staging nothing on failure',
    () async {
      for (final delta in [-1, 1]) {
        await expectLater(
          snapshot([
            blob('skills/pdf/SKILL.md', _skillMd.length),
            {
              ...blob('skills/pdf/scripts/run.sh', _runSh.length + delta),
              'sha': gitBlobId(_runSh),
            },
          ]),
          throwsFormatException,
        );
        expect(Directory(staging).existsSync(), isFalse);
      }
      _servedRunSh = [];
      final fetched = await snapshot([
        blob('skills/pdf/SKILL.md', _skillMd.length),
        {...blob('skills/pdf/scripts/run.sh', 0), 'sha': gitBlobId([])},
      ]);
      expect(
        File((fetched['files'] as List).last[1] as String).lengthSync(),
        0,
      );
    },
  );

  test('fetched into staging, written by the worker, undone', () async {
    final (plan, result) = await fetched();
    expect(result['description'], 'Reads PDFs.');
    expect(result['scripts'], ['scripts/run.sh']);
    expect(
      [for (final f in result['files'] as List) f[0]],
      ['SKILL.md', 'scripts/run.sh'],
    );
    final staged = (result['files'] as List).first[1] as String;
    expectPrivateAccess(staged, 0x180);
    final backups = p.join(home.path, '.config/maprisma/connection-backups');
    final applied = await applyPlan(
      encodePlan(plan, backups),
      posix,
      home.path,
      stagingRoot: staging,
    );
    final script = File(p.join(home.path, '.agents/skills/pdf/scripts/run.sh'));
    expect(script.readAsStringSync(), 'echo hi\n');
    if (Platform.isWindows) {
      expectPrivateAccess(script.path, 0x180);
    } else {
      expect(script.statSync().mode & 0x40, 0x40);
    }
    expect(Directory(p.dirname(staged)).existsSync(), isFalse);
    final restored = ConfigFiles(
      posix,
      home.path,
    ).undo(applied['backup'] as String);
    expect(restored, isNotNull);
    expect(script.existsSync(), isFalse);
  });

  test(
    'instruction review uses the staged revision and hides local paths',
    () async {
      final (_, result) = await fetched();
      final exposed = WebSkills(() => 'token').register(result, 'PDF');
      expect(exposed['instructions'], utf8.decode(_skillMd));
      expect(exposed['instructions_truncated'], isFalse);
      expect(jsonEncode(exposed), isNot(contains(staging)));
      expect(exposed['commit'], _commit);
    },
  );

  test(
    'large instructions are bounded and executable files identified',
    () async {
      final large = utf8.encode('a' * 70000);
      final result = await fetchSkill(
        'someone/skills',
        'pdf',
        staging,
        posix,
        get: (url, limit, accept) async {
          if (url.contains('/git/trees/')) {
            return utf8.encode(
              jsonEncode({
                'tree': [
                  {
                    'path': 'SKILL.md',
                    'type': 'blob',
                    'mode': '100644',
                    'size': large.length,
                    'sha': gitBlobId(large),
                  },
                  for (final file in ['app', 'task.PS1'])
                    {
                      'path': file,
                      'type': 'blob',
                      'mode': file == 'app' ? '100755' : '100644',
                      'size': _runSh.length,
                      'sha': gitBlobId(_runSh),
                    },
                ],
              }),
            );
          }
          if (url.endsWith('SKILL.md')) return large;
          if (url.endsWith('/app') || url.endsWith('.PS1')) return _runSh;
          return _get(url, limit, accept);
        },
      );
      expect(result['instructions'], 'a' * 65536);
      expect(result['instructions_truncated'], isTrue);
      expect(result['scripts'], ['app', 'task.PS1']);
    },
  );

  test('the preview names readers of an empty shared folder', () async {
    final bin = Directory(p.join(home.path, 'bin'))..createSync();
    for (final name in ['codex', 'claude']) {
      if (Platform.isWindows) {
        File(p.join(bin.path, '$name.cmd')).writeAsStringSync('@echo 1.0\r\n');
      } else {
        final file = File(p.join(bin.path, name))
          ..writeAsStringSync('#!/bin/sh\necho 1.0\n');
        Process.runSync('chmod', ['+x', file.path]);
      }
    }
    final core = CoreService(
      migrate: false,
      environment: {
        'HOME': home.path,
        'USERPROFILE': home.path,
        'PATH': bin.path,
        'MAPRISMA_DESKTOP': 'generic',
        'MAPRISMA_SCAN_PROC': p.join(home.path, 'proc'),
        'MAPRISMA_SCAN_SYSTEM_ROOT': home.path,
      },
    );
    final (_, result) = await fetched();
    final exposed = core.webSkills.register(result, 'PDF');
    addTearDown(core.dispose);
    expect(
      () => core.webSkillRoute('skills.web_preview', {
        'fetched': exposed['fetched'],
        'folder': sharedSkills,
        'agents': ['claude'],
      }),
      throwsFormatException,
    );
    final preview = core.webSkillRoute('skills.web_preview', {
      'fetched': exposed['fetched'],
      'folder': sharedSkills,
      'agents': [],
    });
    expect(preview['agents'], contains('Codex'));
    expect(preview['agents'], isNot(contains('Claude Code')));
    expect(preview['new_files'], hasLength(2));
    expect(
      Directory(p.join(home.path, '.agents', 'skills')).existsSync(),
      isFalse,
    );
  });

  test(
    'audit lookup matches one exact directory record and limits text',
    () async {
      final calls = <String>[];
      final result = await skillAudits(
        'demo/tools',
        'pdf',
        get: (url, limit, contentType) async {
          calls.add(url);
          expect(contentType, 'application/json');
          expect(limit, 128 * 1024);
          return utf8.encode(
            jsonEncode({
              'id': 'demo/tools/pdf',
              'source': 'demo/tools',
              'slug': 'pdf',
              'audits': [
                {
                  'provider': 'Example',
                  'status': 'warn',
                  'auditedAt': '2026-12-29T20:30:09.567021+00:00',
                  'summary': 'Tools\nneeded',
                },
                {
                  'provider': 'Test Lab',
                  'status': 'green',
                  'auditedAt': 'broken',
                  'summary': 'x' * 1500,
                },
              ],
            }),
          );
        },
      );
      expect(calls, ['https://skills.sh/api/v1/skills/audit/demo/tools/pdf']);
      expect(result.first, {
        'provider': 'Example',
        'status': 'warn',
        'date': '2026-12-29',
        'summary': 'Tools needed',
      });
      expect(result.last['date'], '');
      expect(result.last['status'], 'unknown');
      expect(result.last['summary']!.length, 601);
    },
  );

  test(
    'audits refuse bad paths before the network and unrelated results',
    () async {
      var count = 0;
      Future<List<int>> get(String url, int limit, String contentType) async {
        count++;
        return utf8.encode(
          jsonEncode({
            'id': 'other/tools/pdf',
            'source': 'demo/tools',
            'slug': 'pdf',
            'audits': [
              {'provider': 'Test Lab', 'status': 'pass'},
            ],
          }),
        );
      }

      for (final (repo, id) in [
        ('demo/tools', '../path'),
        ('demo/tool#s', 'pdf'),
        ('//a', 'pdf'),
      ]) {
        await expectLater(
          skillAudits(repo, id, get: get),
          throwsFormatException,
        );
      }
      expect(count, 0);
      await expectLater(
        skillAudits('demo/tools', 'pdf', get: get),
        throwsFormatException,
      );
      expect(count, 1);
    },
  );

  test('a staged file changed since the review is not written', () async {
    final (plan, result) = await fetched();
    File((result['files'] as List).first[1] as String).writeAsStringSync('x');
    await expectLater(
      applyPlan(
        encodePlan(plan, p.join(home.path, 'backups')),
        posix,
        home.path,
        stagingRoot: staging,
      ),
      throwsStateError,
    );
    expect(
      File(p.join(home.path, '.agents/skills/pdf/SKILL.md')).existsSync(),
      isFalse,
    );
  });

  test('only files in the staging folder, and only plain entries', () async {
    final (plan, _) = await fetched();
    final outside = Plan(
      '',
      '',
      'pdf',
      filesStaged: [(p.join(home.path, 'x'), '/etc/hostname', '0' * 64, false)],
    );
    await expectLater(
      applyPlan(
        encodePlan(outside, p.join(home.path, 'backups')),
        posix,
        home.path,
        stagingRoot: staging,
      ),
      throwsStateError,
    );
    final body = jsonDecode(utf8.decode(encodePlan(plan, '/tmp/b'))) as Map;
    for (final bad in [
      [
        ['relative', '/x', '0' * 64, false],
      ],
      [
        ['/a', '/x', 'nothex', false],
      ],
      [
        ['/a', '/x', '0' * 64, 'yes'],
      ],
      'not a list',
    ]) {
      expect(
        () =>
            decodePlan(utf8.encode(jsonEncode({...body, 'files_staged': bad}))),
        throwsFormatException,
      );
    }
  });

  test('refused: bad repository or id, a skill without SKILL.md', () async {
    expect(
      () => fetchSkill('no-slash', 'pdf', staging, posix, get: _get),
      throwsFormatException,
    );
    expect(
      () => fetchSkill('someone/skills', 'x\n', staging, posix, get: _get),
      throwsFormatException,
    );
    expect(
      () => fetchSkill('someone/skills', 'docx', staging, posix, get: _get),
      throwsFormatException,
    );
  });

  test('every file comes from one resolved commit', () async {
    final result = await fetchSkill(
      'someone/skills',
      'pdf',
      staging,
      posix,
      get: _get,
    );
    expect(result['commit'], _commit);
    expect(_urls.first, commitUrl('someone/skills'));
    expect(_urls.skip(1).every((u) => u.contains(_commit)), isTrue);
    expect(
      _urls.any((u) => u.contains('/HEAD')),
      isTrue,
    ); // only the commit lookup
    expect(_urls.skip(1).any((u) => u.contains('/HEAD')), isFalse);
  });

  test('a file of another version is refused', () async {
    _servedRunSh = utf8.encode('echo no\n'); // the branch moved meanwhile
    await expectLater(
      fetchSkill('someone/skills', 'pdf', staging, posix, get: _get),
      throwsA(isA<FormatException>()),
    );
  });

  test('Git blob id', () {
    // `printf 'hello\n' | git hash-object --stdin`
    expect(
      gitBlobId(utf8.encode('hello\n')),
      'ce013625030ba8dba906f756967f9e9ca394464a',
    );
  });
}
