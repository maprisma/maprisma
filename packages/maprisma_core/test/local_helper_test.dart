import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/local_helper.dart';
import 'package:test/test.dart';

// No helper is promised to keep data on this PC: every one names its server,
// Ollama's models come last (a preference only), and the activity log goes to
// a helper only with the user's consent for that very helper.
void main() {
  final pi = Adapter.parse('command = "pi"\nname = "Pi"\n');
  const gb = 1024 * 1024 * 1024;
  Map rt(String key, String name, String address, List<String> models) => {
    'key': key,
    'name': name,
    'installed': true,
    'address': address,
    'models': models,
  };
  final runtimes = [
    rt('ollama', 'Ollama', '127.0.0.1:11434', [
      'qwen3:30b',
      'gpt-oss:120b-cloud',
    ]),
    rt('llamacpp', 'llama.cpp', '127.0.0.1:8080', ['gemma-4-26B']),
  ];

  List<HelperCandidate> found(List<Map> providers) =>
      helperCandidates([pi], (_) => providers, runtimes, (_, model) => 9 * gb);

  test('Ollama candidates come last', () {
    final all = found([
      {
        'name': 'ollama-local',
        'local': true,
        'runtime': 'Ollama',
        'port': 11434,
      },
      {
        'name': 'llama-local',
        'local': true,
        'runtime': 'llama.cpp',
        'port': 8080,
      },
    ]);
    expect(
      [for (final c in all) c.model],
      ['gemma-4-26B', 'qwen3:30b', 'gpt-oss:120b-cloud'],
    );
    expect([for (final c in all) helperLast(c)], [false, true, true]);
  });

  test(
    'a provider on the port Ollama listens on is Ollama, whatever its name',
    () {
      final all = found([
        {
          'name': 'llama-local',
          'local': true,
          'runtime': 'llama.cpp',
          'port': 11434,
        },
      ]);
      expect({for (final c in all) c.runtime}, {'ollama'});
      expect(all.every(helperLast), isTrue);
    },
  );

  test('an Ollama address without a port means its usual port', () {
    final all = helperCandidates(
      [pi],
      (_) => [
        {
          'name': 'llama-local',
          'local': true,
          'runtime': 'llama.cpp',
          'port': 11434,
        },
      ],
      [
        rt('ollama', 'Ollama', 'localhost', ['qwen3:30b']),
        rt('llamacpp', 'llama.cpp', '127.0.0.1:8080', ['gemma-4-26B']),
      ],
      (_, model) => 9 * gb,
    );
    expect(
      [for (final c in all) (c.runtime, c.model)],
      [('ollama', 'qwen3:30b')],
    );
    expect(
      helperLabel(all.single, 'Pi', 'Ollama', 'localhost'),
      'Pi · Ollama at localhost:11434 · qwen3:30b',
    );
  });

  test('the consent id names agent, provider, server, address and model', () {
    final c = found([
      {
        'name': 'llama-local',
        'local': true,
        'runtime': 'llama.cpp',
        'port': 8080,
      },
    ]).single;
    expect(
      helperConsentId('local-helper', c),
      'local-helper:pi:llama-local:llamacpp:127.0.0.1:8080:gemma-4-26B',
    );
    expect(helperConsentId('codex'), 'codex');
    expect(
      helperLabel(c, 'Pi', 'llama.cpp', '127.0.0.1:8080'),
      'Pi · llama.cpp at 127.0.0.1:8080 · gemma-4-26B',
    );
  });

  test(
    'a provider configured on another loopback port shows that port and changes consent id',
    () {
      final c = found([
        {
          'name': 'llama-local',
          'local': true,
          'runtime': 'llama.cpp',
          'port': 9999,
          'address': '127.0.0.1:9999',
        },
      ]).single;
      expect(c.address, '127.0.0.1:9999');
      expect(
        helperLabel(c, 'Pi', 'llama.cpp'),
        'Pi · llama.cpp at 127.0.0.1:9999 · gemma-4-26B',
      );
      expect(
        helperConsentId('local-helper', c),
        'local-helper:pi:llama-local:llamacpp:127.0.0.1:9999:gemma-4-26B',
      );
    },
  );

  group('a confirmed helper on Ollama', () {
    late Directory home;
    late CoreService service;
    late Directory config;
    const id = 'local-helper:pi:ollama-local:ollama:127.0.0.1:11434:qwen3:30b';
    void allowLog() => File('${config.path}/settings.json').writeAsStringSync(
      jsonEncode({
        'ask_ai': {
          'data': {'maprisma.activity_log_online': true},
        },
      }),
    );
    setUp(() {
      home = Directory.systemTemp.createTempSync('maprisma-ollama-helper-');
      final bin = Directory('${home.path}/bin')..createSync();
      for (final name in ['pi', 'ollama']) {
        final f = File('${bin.path}/$name')
          ..writeAsStringSync('#!/bin/sh\necho 1.0.0\n');
        Process.runSync('chmod', ['+x', f.path]);
      }
      Directory(
        '${home.path}/.ollama/models/manifests/registry.ollama.ai/library/qwen3',
      ).createSync(recursive: true);
      File(
        '${home.path}/.ollama/models/manifests/registry.ollama.ai/library/qwen3/30b',
      ).writeAsStringSync('{}');
      Directory('${home.path}/.pi/agent').createSync(recursive: true);
      File('${home.path}/.pi/agent/models.json').writeAsStringSync(
        jsonEncode({
          'providers': {
            'ollama-local': {
              'baseUrl': 'http://127.0.0.1:11434/v1',
              'models': [
                {'id': 'qwen3:30b'},
              ],
            },
          },
        }),
      );
      final environment = {
        'HOME': home.path,
        'PATH': bin.path,
        'MAPRISMA_DESKTOP': 'generic',
      };
      SettingsStore(AppIdentity(environment: environment)).update({
        'values': {
          'ai_local_helper': {
            'agent': 'pi',
            'provider': 'ollama-local',
            'model': 'qwen3:30b',
          },
        },
      });
      config = Directory('${home.path}/.config/maprisma-ai')
        ..createSync(recursive: true);
      service = CoreService(environment: environment, migrate: false);
    });
    tearDown(() {
      service.dispose();
      home.deleteSync(recursive: true);
    });

    test('is offered with its server and a consent id', () {
      final snapshot = service.dispatch('helper.snapshot', {});
      final candidates = snapshot['candidates'] as List;
      expect(candidates.single['id'], id);
      expect(candidates.single['label'], startsWith('Pi · Ollama at '));
      expect(candidates.single.containsKey('local'), isFalse);
      expect(snapshot.containsKey('chosen_local'), isFalse);
      expect(snapshot['chosen_id'], id);
      expect(snapshot['chosen_label'], candidates.single['label']);
      final helper = service.smartHelpers().first;
      expect(helper['command'], 'local-helper');
      expect(helper['name'], contains('Ollama at '));
      expect(helper.containsKey('may_forward'), isFalse);
    });

    test('reports need the Ask AI rule and this helper\'s consent', () {
      final listed =
          (service.dispatch('reports.helpers', {})['helpers'] as List)
              .where((h) => h['command'] == 'local-helper')
              .single;
      expect(listed['id'], id);
      expect(listed['approved'], false);
      Matcher fails(String code) =>
          throwsA(isA<ServiceError>().having((e) => e.code, 'code', code));
      void generate() =>
          service.dispatch('reports.generate', {'helper': 'local-helper'});
      // No helper is exempt from the Ask AI rule, local or not.
      expect(generate, fails('online_blocked'));
      allowLog();
      expect(generate, fails('helper_not_approved'));
      // An approval of another model, server or port does not count.
      service.dispatch('settings.update', {
        'values': {
          'ai_report_helpers': [
            'local-helper:pi:ollama-local:llamacpp:127.0.0.1:11434:qwen3:30b',
            'local-helper:pi:ollama-local:ollama:127.0.0.1:11435:qwen3:30b',
          ],
        },
      });
      expect(generate, fails('helper_not_approved'));
      service.dispatch('settings.update', {
        'values': {
          'ai_report_helpers': [id],
        },
      });
      expect(
        (service.dispatch('reports.helpers', {})['helpers'] as List)
            .singleWhere((h) => h['command'] == 'local-helper')['approved'],
        true,
      );
      // Past both gates: the next check is the log itself.
      expect(generate, fails('log_off'));
      // Changing the agent's configured port invalidates the prior approval.
      File('${home.path}/.pi/agent/models.json').writeAsStringSync(
        jsonEncode({
          'providers': {
            'ollama-local': {
              'baseUrl': 'http://127.0.0.1:11435/v1',
              'models': [
                {'id': 'qwen3:30b'},
              ],
            },
          },
        }),
      );
      final moved = service.dispatch('helper.snapshot', {});
      expect(
        moved['chosen_id'],
        'local-helper:pi:ollama-local:ollama:127.0.0.1:11435:qwen3:30b',
      );
      expect(moved['chosen_label'], contains('127.0.0.1:11435'));
      expect(generate, fails('helper_not_approved'));
    });
  });
}
