import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/local_helper.dart';
import 'package:test/test.dart';

// Ollama is not local: its chat API can forward a question to a cloud model,
// so a helper on it comes after the local ones and never counts as local.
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

  test('Ollama candidates come last and are not local', () {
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
    expect([for (final c in all) helperStaysLocal(c)], [true, false, false]);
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
      expect(all, isEmpty);
    },
  );

  test('only a local one is suggested', () {
    final all = found([
      {
        'name': 'ollama-local',
        'local': true,
        'runtime': 'Ollama',
        'port': 11434,
      },
    ]);
    expect(all, isNotEmpty);
    expect(
      suggestHelper(all.where(helperStaysLocal).toList(), 24 * gb),
      isNull,
    );
  });

  group('a confirmed helper on Ollama', () {
    late Directory home;
    late CoreService service;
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
      service = CoreService(environment: environment, migrate: false);
    });
    tearDown(() {
      service.dispose();
      home.deleteSync(recursive: true);
    });

    test('is offered, but not as local, not suggested and not for topics', () {
      final snapshot = service.dispatch('helper.snapshot', {});
      expect(snapshot['candidates'], [
        {
          'key': {
            'agent': 'pi',
            'provider': 'ollama-local',
            'model': 'qwen3:30b',
          },
          'label': 'Pi · Ollama · qwen3:30b',
          'local': false,
        },
      ]);
      expect(snapshot['suggested'], isNull);
      expect(snapshot['chosen'], isNotNull);
      expect(snapshot['chosen_local'], false);
      final helper = service.smartHelpers().first;
      expect(helper['command'], 'local-helper');
      expect(helper['local'], false);
      expect(helper['may_forward'], true);
    });

    test('reports take it only with the online consent', () {
      final helpers = service.dispatch('reports.helpers', {});
      expect(helpers['online_allowed'], false);
      expect(
        (helpers['helpers'] as List).where(
          (h) => h['command'] == 'local-helper',
        ),
        isEmpty,
      );
      expect(
        () => service.dispatch('reports.generate', {'helper': 'local-helper'}),
        throwsA(
          isA<ServiceError>().having((e) => e.code, 'code', 'online_blocked'),
        ),
      );
    });
  });
}
