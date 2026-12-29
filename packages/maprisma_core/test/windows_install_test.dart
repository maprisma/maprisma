import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/first_agent.dart';
import 'package:maprisma_core/src/installers.dart';
import 'package:maprisma_core/src/windows_install.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('Windows installs', () {
    late Directory home;
    late Map<String, String> env;
    late CoreService core;
    File binary(String name) =>
        File(p.join(home.path, name))..createSync(recursive: true);

    setUp(() {
      home = Directory.systemTemp.createTempSync('maprisma windows ');
      env = {
        for (final key in [
          'HOME',
          'USERPROFILE',
          'LOCALAPPDATA',
          'APPDATA',
          'PATH',
        ])
          key: home.path,
      };
      binary('mise.exe');
      binary('winget.exe');
      core = CoreService(migrate: false, environment: env);
    });
    tearDown(() {
      core.dispose();
      home.deleteSync(recursive: true);
    });

    test(
      'agent review uses the embedded terminal and rechecks the executable',
      () {
        final preview = core.actions.preview({
          'action': 'install',
          'command': 'codex',
        });
        expect(preview['commands'], [
          'winget.exe install --id OpenAI.Codex --exact --source winget --no-upgrade',
        ]);
        expect(preview['external'], false);
        expect(preview['runnable'], true);
        File(p.join(home.path, 'winget.exe')).deleteSync();
        expect(
          () => core.actions.apply(preview['preview']),
          throwsFormatException,
        );
        expect(windowsInstall('agent', 'codex', env), isNull);
        expect(windowsInstall('agent', 'other', env), isNull);
      },
    );
    test('guide has native prerequisites, never mise', () {
      final guide = guideSnapshot(
        core.addons,
        core.reads.files,
        core.reads.catalog,
        {},
        (s) => s,
      );
      expect(jsonEncode(guide), isNot(contains('mise')));
      expect(jsonEncode(guide), contains('install-node'));
      final node = core.actions.resolve({
        'command': 'node',
        'kind': 'tool',
        'action': 'install',
      });
      expect(node.argv, contains('OpenJS.NodeJS.LTS'));
      binary('npm.cmd');
      expect(
        windowsInstall('agent', 'gemini', env)!.last,
        '@google/gemini-cli',
      );
    });
    test('Ask AI discovers a new WinGet link during the same session', () {
      binary('Microsoft/WinGet/Links/codex.exe');
      expect(core.smartHelpers().map((h) => h['command']), contains('codex'));
      expect(
        core.reads.catalog
            .scan()
            .firstWhere((a) => a.command == 'codex')
            .installed,
        isTrue,
      );
    });
    test(
      'provider review rejects Linux tools, substitutions and stale plans',
      () async {
        final installers = Installers(core.reads.files);
        expect(installers.find('tool', 'mise'), isNull);
        await expectLater(
          installers.prepare({'kind': 'tool', 'key': 'mise'}),
          throwsFormatException,
        );
        final selection = {'kind': 'runtime', 'key': 'ollama'};
        final record = await installers.prepare(selection);
        final plans = InstallerPlans(() => 'token');
        final preview = plans.register(record);
        expect(preview['command'], contains('--id Ollama.Ollama --exact'));
        expect(preview['has_service'], isFalse);
        final plan = plans.apply({
          'installer': 'token',
          'start_now': false,
          'start_at_login': false,
        }, (p) => p);
        Future<void> execute() async {
          await installers.execute(utf8.encode(jsonEncode(plan)), (f, t) {});
        }

        final argv = record['source']['argv'] as List;
        argv.add('--force');
        await expectLater(execute(), throwsFormatException);
        argv.removeLast();
        binary('Programs/Ollama/ollama.exe');
        await expectLater(execute(), throwsFormatException);
      },
    );
  }, skip: !Platform.isWindows);
}
