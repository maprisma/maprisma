import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/agent_catalog.dart';
import 'package:maprisma_core/src/agent_details.dart';
import 'package:maprisma_core/src/agent_start.dart';
import 'package:maprisma_core/src/desktop.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:maprisma_core/src/service_i18n.dart';
import 'package:maprisma_core/src/settings.dart';
import 'package:test/test.dart';

void main() {
  if (!Platform.isLinux) return;
  late String home;
  late AgentStart launch;
  late DetailReaders details;

  File write(String path, String text) => File('$home/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  File model(String name, {String config = '{}'}) {
    Map layer(String kind, String data) {
      final bytes = utf8.encode(data);
      final hash = sha256.convert(bytes);
      write('models/blobs/sha256-$hash', data);
      return {
        'mediaType': 'application/vnd.ollama.image.$kind',
        'digest': 'sha256:$hash',
        'size': bytes.length,
      };
    }

    return write(
      'models/manifests/registry.ollama.ai/library/$name/latest',
      jsonEncode({
        'schemaVersion': 2,
        'config': layer('config', config),
        'layers': [layer('model', 'test')],
      }),
    );
  }

  Map<String, dynamic> request(String command) => {
    'command': command,
    'path': home,
    'outside': false,
    'ollama_model': 'tiny:latest',
  };

  setUp(() {
    home = Directory.systemTemp.createTempSync('maprisma-local-test-').path;
    addTearDown(() => Directory(home).deleteSync(recursive: true));
    final env = {
      'HOME': home,
      'PATH': '$home/bin',
      'MAPRISMA_SCAN_PROC': '$home/proc',
      'MAPRISMA_SCAN_SYSTEM_ROOT': '$home/system',
      'ANTHROPIC_BASE_URL': 'unset-me',
      'OPENAI_BASE_URL': 'unset-me',
      'CLAUDE_CODE_USE_BEDROCK': 'unset-me',
      'CODEX_HOME': 'unset-me',
      'CLAUDE_CONFIG_DIR': 'unset-me',
      'OPENAI_API_KEY': 'unset-me',
      'HTTP_PROXY': 'unset-me',
    };
    final identity = AppIdentity(environment: env);
    final files = ScanFiles(identity);
    final desktop = GenericDesktop(env);
    final settings = SettingsStore(identity);
    final adapters = builtinAdapters()
        .where((a) => ['claude', 'codex', 'pi'].contains(a.command))
        .toList();
    for (final a in adapters) {
      final file = write('bin/${a.command}', r'''#!/bin/sh
echo "$*"
echo "$HOME"
/usr/bin/env
''');
      expect(Process.runSync('chmod', ['700', file.path]).exitCode, 0);
    }
    details = DetailReaders(files, desktop, ServiceI18n(identity, settings));
    launch = AgentStart(
      identity,
      settings,
      AgentCatalog(files, desktop, adapters: adapters),
      desktop,
    );
    addTearDown(launch.sessions.close);
    write('proc/7/comm', 'ollama\n');
    write('proc/7/cmdline', 'ollama\x00serve\x00');
    write('proc/7/environ', 'OLLAMA_MODELS=$home/models\x00');
    write(
      'proc/net/tcp',
      'header\n0: 0100007F:2CAA 0 0A 0 0 0 ${files.posix.uid} 0 765\n',
    );
    Link('$home/proc/7/fd/8').createSync('socket:[765]', recursive: true);
    model('tiny');
  });

  test(
    'only an installed compatible agent and complete local models are offered',
    () {
      for (final agent in launch.catalog.scan()) {
        expect(
          details.actions(agent)['ollama_session'] == true,
          agent.command != 'pi',
        );
      }
      model('alias', config: '{"remote_host":"https://example.invalid"}');
      model('vector', config: '{"capabilities":["embedding"]}');
      model('tiny-cloud');
      model('-unsafe');
      write('models/manifests/registry.ollama.ai/library/broken/latest', '{}');
      expect(launch.ollamaModels({'command': 'codex'}), {
        'running': true,
        'models': ['tiny:latest'],
      });
      expect(
        () => launch.ollamaModels({'command': 'pi'}),
        throwsFormatException,
      );
      expect(
        () => launch.ollamaModels({'command': 'codex', 'url': 'other'}),
        throwsFormatException,
      );
      File('$home/bin/codex').deleteSync();
      expect(
        () => launch.ollamaModels({'command': 'codex'}),
        throwsFormatException,
      );
    },
  );

  test('a name alone does not grant an add-on the local CLI route', () {
    final adapter = Adapter({'command': 'codex', 'name': 'Unrelated'});
    final agent = AgentRecord(
      adapter,
      name: 'Unrelated',
      icon: '',
      installed: true,
    );
    expect(details.actions(agent).containsKey('ollama_session'), isFalse);
    final start = AgentStart(
      launch.identity,
      launch.settings,
      AgentCatalog(launch.catalog.files, launch.desktop, adapters: [adapter]),
      launch.desktop,
    );
    expect(
      () => start.ollamaModels({'command': 'codex'}),
      throwsFormatException,
    );
    expect(() => start.start(request('codex')), throwsFormatException);
  });

  test('rejects remote, stale, unsupported or implicit choices', () {
    void refuse(Map<String, dynamic> params) =>
        expect(() => launch.start(params), throwsFormatException);
    final req = request('codex');
    for (final model in [
      null,
      1,
      '',
      'tiny',
      'tiny:missing',
      '--help:latest',
      '../tiny:latest',
      'tiny:cloud',
      'tiny:latest;echo',
    ]) {
      refuse({...req, 'ollama_model': model});
    }
    refuse(request('pi'));
    refuse({...req, 'outside': true});
    refuse({...req, 'url': 'other'});
    expect(launch.ollamaModels({'command': 'codex'})['running'], true);
    model('tiny').deleteSync();
    refuse(req);
    model('tiny');
    write(
      'proc/7/environ',
      'OLLAMA_MODELS=$home/models\x00OLLAMA_HOST=http://remote.invalid:11434\x00',
    );
    refuse(req);
    write('proc/7/environ', 'OLLAMA_MODELS=$home/models\x00');
    Link('$home/proc/7/fd/8').deleteSync();
    refuse(req);
    expect(launch.sessions.items, isEmpty);
  });

  for (final command in ['codex', 'claude']) {
    test(
      '$command starts one isolated PTY and leaves the normal profile intact',
      () async {
        final result = launch.start(request(command));
        final id = result['session'] as String;
        final output = StringBuffer();
        for (var i = 0; i < 200; i++) {
          final read = launch.sessions.read(id);
          output.write(read['text']);
          if (read['ended'] == true) break;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        final text = output.toString();
        final lines = const LineSplitter().convert(text);
        expect(text, isNot(contains('unset-me')));
        expect(lines, contains('OLLAMA_HOST=127.0.0.1:11434'));
        final temporary = Directory(lines[1]);
        expect(temporary.path, isNot(home));
        expect(temporary.existsSync(), true);
        if (command == 'codex') {
          expect(lines.first, '--oss --local-provider ollama -m tiny:latest');
          expect(lines, contains('CODEX_HOME=${temporary.path}/.codex'));
        } else {
          expect(
            lines.first,
            '--bare --setting-sources user --strict-mcp-config --model tiny:latest',
          );
          expect(lines, contains('ANTHROPIC_BASE_URL=http://127.0.0.1:11434'));
          expect(lines, contains('ANTHROPIC_AUTH_TOKEN=ollama'));
          expect(lines, contains('ANTHROPIC_API_KEY='));
        }
        if (command == 'codex') {
          launch.sessions.close();
        } else {
          launch.sessions.stop(id);
        }
        expect(temporary.existsSync(), false);
        expect(launch.identity.environment['OPENAI_BASE_URL'], 'unset-me');
        expect(Directory('$home/.codex').existsSync(), false);
        expect(Directory('$home/.claude').existsSync(), false);
        expect(
          jsonEncode(launch.settings.load()),
          isNot(contains('tiny:latest')),
        );
      },
    );
  }
}
