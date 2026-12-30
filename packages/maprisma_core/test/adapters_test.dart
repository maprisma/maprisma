import 'support/private_fixture.dart';
import 'support/test_link.dart';
import 'dart:io';
import 'package:test/test.dart';
import 'package:maprisma_core/src/agent_start.dart' show isAgentSessionVar;
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/adapter_assets.g.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/scan_files.dart';

void main() {
  test('project setup cannot launch a different command', () {
    const base = {'command': 'worker', 'name': 'Worker'};
    expect(
      () => Adapter({
        ...base,
        'project': {
          'stdin': true,
          'plan': ['worker'],
          'run': ['worker'],
          'setup': ['sh'],
          'permissions': 'Read only',
        },
      }),
      throwsA(isA<AdapterError>()),
    );
  });

  group('no prompt in argv (2.2.4)', () {
    const base = {'command': 'x', 'name': 'X'};
    Map<String, dynamic> project(Map<String, dynamic> extra) => {
      'plan': ['x', 'plan'],
      'run': ['x', 'run'],
      'permissions': 'p',
      ...extra,
    };

    test('ask, research and project with {prompt} or without stdin are '
        'left out, the rest of the add-on stays', () {
      for (final (key, table) in [
        (
          'ask',
          {
            'argv': ['x', '-p', '{prompt}'],
          },
        ),
        (
          'ask',
          {
            'argv': ['x', '-p', '{prompt}'],
            'stdin': true,
          },
        ),
        (
          'ask',
          {
            'argv': ['x', '-p'],
          },
        ),
        (
          'ask',
          {
            'argv': ['x', '-p'],
            'stdin': 'text',
          },
        ),
        (
          'ask',
          {
            'argv': ['x', '--q={prompt_file}'],
          },
        ),
        (
          'ask',
          {
            'argv': ['x', '{prompt_file}', '{prompt_file_instruction}'],
          },
        ),
        (
          'ask',
          {
            'argv': ['x', '{prompt_file}'],
            'stdin': true,
          },
        ),
        (
          'research',
          {
            'argv': ['x', '-'],
          },
        ),
        (
          'research',
          {
            'argv': ['x', '{prompt}'],
            'stdin': true,
          },
        ),
        (
          'research',
          {
            'argv': ['x', '{prompt_file}'],
          },
        ),
        (
          'project',
          project({
            'plan': ['x', '{prompt}'],
          }),
        ),
        (
          'project',
          project({
            'stdin': true,
            'run': ['x', '{prompt}'],
          }),
        ),
        ('project', project({})),
        (
          'project',
          project({
            'plan': ['x', '{prompt_file}'],
            'run': ['x', 'run'],
          }),
        ),
      ]) {
        final a = Adapter({
          ...base,
          'home': '~/.x',
          key: table,
          'task': {
            'argv': ['x', '{prompt}'],
          },
        });
        expect(a.refused, [key], reason: '$table');
        expect(a.table(key), isEmpty, reason: '$table');
        expect(a.facts['home'], '~/.x');
        expect(a.table('task'), isNotEmpty);
      }
    });

    test('the prompt on stdin or in a private file is taken', () {
      final a = Adapter({
        ...base,
        'ask': {
          'argv': ['x', '{effort}', '-p'],
          'stdin': true,
        },
        'research': {
          'argv': ['x', '--schema', '{schema}', '-'],
          'stdin': true,
        },
        'project': project({'stdin': 'agy-stream-json'}),
        'task': {
          'argv': ['x', '-i', '{prompt_file_instruction}'],
        },
      });
      expect(a.refused, isEmpty);
      expect(a.table('ask')['stdin'], true);
      expect(a.table('project')['stdin'], 'agy-stream-json');
      final files = Adapter({
        ...base,
        'ask': {
          'argv': ['x', '{prompt_file_instruction}'],
        },
        'project': project({
          'plan': ['x', '-i', '{prompt_file}'],
          'run': ['x', '{prompt_file_instruction}'],
        }),
        'task': {
          'argv': ['x', '-i', '{prompt_file}'],
        },
      });
      expect(files.refused, isEmpty);
      for (final bad in [
        {
          'argv': ['x'],
        },
        {
          'argv': ['x', '{prompt}', '{prompt_file}'],
        },
        {
          'argv': ['x', '--file={prompt_file}'],
        },
      ]) {
        expect(
          () => Adapter({...base, 'task': bad}),
          throwsA(isA<AdapterError>()),
          reason: '$bad',
        );
      }
    });

    test('no shipped adapter puts a prompt into argv', () {
      for (final source in builtinAdapterSources.values) {
        final a = Adapter.parse(source as String);
        expect(a.refused, isEmpty, reason: a.command);
        expect(source.contains('"{prompt}"'), isFalse, reason: a.command);
        for (final key in ['ask', 'research', 'project']) {
          for (final argv in [
            a.table(key)['argv'],
            for (final phase in Adapter.projectPhases) a.table(key)[phase],
          ]) {
            if (argv is! List) continue;
            expect(
              argv.any((v) => '$v'.contains('{prompt}')),
              isFalse,
              reason: '${a.command} $key',
            );
          }
        }
      }
      final agy = builtinAdapters().firstWhere((a) => a.command == 'agy');
      expect(agy.table('ask')['stdin'], 'agy-stream-json');
      expect(agy.table('ask')['argv'], isNot(contains('-p')));
      expect(agy.table('project')['stdin'], 'agy-stream-json');
    });
  });

  test('Pi managed project profile grants only read and search tools', () {
    final profile = builtinAdapters()
        .firstWhere((adapter) => adapter.command == 'pi')
        .table('project');
    expect(profile['access_modes'], ['read-only']);
    for (final key in ['plan', 'run']) {
      final argv = (profile[key] as List).cast<String>();
      expect(argv[argv.indexOf('--tools') + 1], 'read,grep,find,ls');
      expect(
        argv,
        containsAll(['--no-mcp', '--no-extensions', '--no-approve']),
      );
    }
    expect(profile['setup'], contains('--no-tools'));
    expect(profile['setup'], contains('--no-context-files'));
  });

  test('all shipped adapters parse and their keys remain strictly typed', () {
    final adapters = builtinAdapters();
    expect(adapters.length, builtinAdapterSources.length);
    expect(adapters.map((a) => a.command).toSet().length, adapters.length);
    for (final a in adapters) {
      expect(a.icon, isA<String>());
    }
    const base = {'command': 'test-agent', 'name': 'Test Agent'};
    for (final e in (adapterSchema['TOP'] as Map).entries) {
      final wrong = switch (e.value) {
        'text' => true,
        'true/false' => 'yes',
        'a list of texts' => [1],
        'a table' => [],
        'tables' => [1],
        _ => null,
      };
      expect(
        () => Adapter({...base, e.key: wrong}),
        throwsA(isA<AdapterError>()),
        reason: e.key,
      );
    }
    expect(
      () => Adapter({...base, 'unknown': 1}),
      throwsA(isA<AdapterError>()),
    );
  });
  test('[project.env] takes plan/run/setup tables of safe variables', () {
    Map<String, dynamic> withEnv(Object env) => {
      'command': 'x',
      'name': 'X',
      'project': {
        'stdin': true,
        'plan': ['x'],
        'run': ['x'],
        'permissions': 'p',
        'env': env,
      },
    };
    final ok = Adapter(
      withEnv({
        'plan': {'GOOSE_MODE': 'auto'},
        'run': {'GOOSE_MODE': 'auto'},
      }),
    );
    expect(ok.table('project')['env'], isA<Map>());
    // Copilot's switches: only "false" (an exported "true" is turned off).
    expect(
      Adapter(
        withEnv({
          'plan': {
            for (final name in [
              'COPILOT_ALLOW_ALL',
              'COPILOT_ASSISTED_APPROVAL',
              'COPILOT_AUTO_UPDATE',
              'GITHUB_COPILOT_PROMPT_MODE_EXTENSIONS',
              'GITHUB_COPILOT_PROMPT_MODE_REPO_HOOKS',
              'GITHUB_COPILOT_PROMPT_MODE_WORKSPACE_MCP',
            ])
              name: 'false',
          },
        }),
      ).table('project')['env'],
      isA<Map>(),
    );
    expect(isAgentSessionVar('CLAUDE_RELAUNCH_SESSION_ADD_DIRS'), isTrue);
    expect(isAgentSessionVar('CLAUDE_BG_SESSION_PERMISSION_RULES'), isTrue);
    for (final bad in [
      {
        'review': {'A': 'b'},
      },
      {'plan': 'A=b'},
      {
        'plan': {'LD_PRELOAD': '/x.so'},
      },
      {
        'plan': {'XDG_CONFIG_HOME': '/x'},
      },
      {
        'plan': {'HOME': '/x'},
      },
      {
        'plan': {'lower': 'x'},
      },
      {
        'plan': {'A': 1},
      },
    ]) {
      expect(
        () => Adapter(withEnv(bad)),
        throwsA(isA<AdapterError>()),
        reason: '$bad',
      );
    }
  });
  test('an [ask] or [task] marked verified = false is not used by the app', () {
    const base = {'command': 'x', 'name': 'X'};
    final a = Adapter({
      ...base,
      'ask': {
        'argv': ['x', '-p'],
        'stdin': true,
        'verified': false,
      },
      'task': {
        'argv': ['x', '{prompt_file_instruction}'],
      },
    });
    expect(a.table('ask'), isEmpty);
    expect(a.table('task')['argv'], ['x', '{prompt_file_instruction}']);
    expect(
      () => Adapter({
        ...base,
        'task': {
          'argv': ['x', '{prompt}'],
          'verified': 'no',
        },
      }),
      throwsA(isA<AdapterError>()),
    );
    // The documentation-only entries of the shipped adapters stay out.
    final gemini = builtinAdapters().firstWhere((a) => a.command == 'gemini');
    expect(gemini.table('task'), isEmpty);
    expect(gemini.table('ask'), isEmpty);
    final hermes = builtinAdapters().firstWhere((a) => a.command == 'hermes');
    expect(hermes.table('ask'), isNotEmpty);
    expect(hermes.table('task'), isEmpty);
  });
  test(
    'prompt/configure declarations never select a shell or embedded template',
    () {
      for (final data in [
        {
          'ask': {
            'argv': ['sh'],
            'stdin': true,
          },
        },
        {
          'task': {
            'argv': ['x', 'embedded{prompt_file}'],
          },
        },
        {
          'configure': [
            {
              'label': 'bad',
              'argv': ['sh'],
            },
          ],
        },
        {
          'start': ['\x00'],
        },
        {
          'closed': {'home_env': 'x=y'},
        },
        {'advise': 'not a table'},
      ]) {
        expect(
          () => Adapter({'command': 'x', 'name': 'X', ...data}),
          throwsA(isA<AdapterError>()),
        );
      }
    },
  );
  test('adapter reader rejects a symbolic link to a valid file', () {
    final home = Directory.systemTemp.createTempSync('adapter-link-');
    addTearDown(() => home.deleteSync(recursive: true));
    final file = writePrivateFixture(
      '${home.path}/a.toml',
      'command="x"\nname="X"',
    );
    final link = '${home.path}/link.toml';
    if (!createTestFileSymlink(link, file.path)) {
      markTestSkipped('Windows symbolic-link privilege unavailable');
      return;
    }
    expect(Adapter.load(file.path).command, 'x');
    expect(() => Adapter.load(link), throwsA(isA<FileSystemException>()));
  });

  test('bounded adapter read refuses FIFOs malformed UTF8 and huge files', () {
    final home = Directory.systemTemp.createTempSync('maprisma-adapter-test-');
    try {
      final file = writePrivateFixture(
        '${home.path}/a.toml',
        'command="x"\nname="X"',
      );
      expect(Adapter.load(file.path).command, 'x');
      if (!Platform.isWindows) {
        expect(
          Process.runSync('/usr/bin/mkfifo', [
            '${home.path}/fifo.toml',
          ]).exitCode,
          0,
        );
        expect(
          () => Adapter.load('${home.path}/fifo.toml'),
          throwsA(isA<FileSystemException>()),
        );
      }
      file.writeAsBytesSync([255, 254]);
      expect(() => Adapter.load(file.path), throwsFormatException);
      file.writeAsStringSync('x' * (adapterMaxBytes + 1));
      expect(
        () => Adapter.load(file.path),
        throwsA(isA<FileSystemException>()),
      );
    } finally {
      home.deleteSync(recursive: true);
    }
  });
  test(
    'scan files cap reads and directory enumeration without creating files',
    () {
      final home = Directory.systemTemp.createTempSync('maprisma-scan-test-');
      try {
        final io = ScanFiles(AppIdentity(environment: {'HOME': home.path}));
        expect(io.list('~/missing'), isEmpty);
        expect(home.listSync(), isEmpty);
        for (var i = 0; i < 20; i++) {
          File('${home.path}/f$i').writeAsStringSync('12345');
        }
        expect(io.list('~', limit: 3).length, 3);
        expect(io.text('~/f0', limit: 4), null);
        if (!fixtureSymlink('${home.path}/linked', '${home.path}/f0')) return;
        expect(io.text('~/linked'), null);
        expect(io.text('~/auth.json'), null);
        expect(io.json('~/missing'), isEmpty);
      } finally {
        home.deleteSync(recursive: true);
      }
    },
  );
}
