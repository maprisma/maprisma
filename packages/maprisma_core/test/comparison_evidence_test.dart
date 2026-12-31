import 'dart:convert';

import 'package:maprisma_core/src/comparison_evidence.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:test/test.dart';

import 'model_choice_test.dart' show llamaSetup;

void main() {
  const path = {
    'agent': 'pi',
    'active': true,
    'model': 'local',
    'endpoint': '127.0.0.1:8080',
    'available': true,
    'loaded': true,
    'agent_ctx': 16384,
    'trained_ctx': 32768,
    'provider_ctx': 8192,
    'parallel': 2,
    'api': 'openai-completions',
  };
  final server = RuntimeRecord('llamacpp', 'Llama')
    ..address = '127.0.0.1:8080'
    ..models = ['local']
    ..running = true;
  final ollama = RuntimeRecord('ollama', 'Ollama')
    ..address = '127.0.0.1:8080'
    ..models = ['local']
    ..running = true;
  const local = {
    'name': 'local',
    'digest': 'digest-private',
    'size': 9999999999,
    'context_length': 4096,
  };
  const single = {'id': 'local'};
  const properties = {
    'model_alias': 'local',
    'total_slots': 4,
    'default_generation_settings': {'n_ctx': 12288},
    'model_path': '/private/model.gguf',
  };
  const router = {
    'id': 'local',
    'status': {'value': 'loaded'},
  };
  const identity = [
    '/private/bin/pi',
    [10, 20, 30],
    'alias-private',
    8080,
    5678,
  ];

  Future<Map> llama({
    Map settings = path,
    List models = const [single],
    Map props = properties,
    List<Object?> machine = identity,
  }) async {
    final routes = <String>[];
    final result = await comparisonSnapshot(server, settings, machine, (
      route,
    ) async {
      routes.add(route);
      return switch (route) {
        '/models' => {'data': models},
        '/props' => props,
        _ => fail('Unexpected provider request'),
      };
    });
    if (models.any((m) => m.containsKey('status'))) {
      expect(routes, ['/models']);
    }
    return result;
  }

  Future<Map> running({Map settings = path, List models = const [local]}) =>
      comparisonSnapshot(ollama, settings, identity, (route) async {
        expect(route, '/api/ps');
        return {'models': models};
      });

  test(
    'OpenCode without a declared limit can run bounded document checks',
    () async {
      final settings = {...path, 'agent': 'opencode', 'compatible': true}
        ..remove('agent_ctx');
      expect((await llama(settings: settings))['context'], 8192);
      expect((await running(settings: settings))['context'], 4096);
      expect(
        (await llama(settings: {...settings, 'trained_ctx': 4096}))['context'],
        4096,
      );
      expect(
        (await llama(settings: {...settings, 'agent_ctx': 3072}))['context'],
        3072,
      );
      expect(
        await llama(settings: Map.of(settings)..remove('provider_ctx')),
        isEmpty,
      );
      expect(
        await llama(settings: Map.of(settings)..remove('trained_ctx')),
        isNot(contains('context')),
      );
    },
  );

  test('caller cannot supply runtime or connection details', () async {
    final (:home, :core) = llamaSetup('local');
    addTearDown(core.dispose);
    for (final extra in [
      {'key': 'unsupported'},
      {'agent': 'unknown'},
      {'model': 'path/../local'},
      {'model': 'local:cloud'},
      {'context': 65536},
      {'program': '/bin/pi'},
      {'endpoint': 'http://elsewhere'},
      {'revision': 'stale'},
    ]) {
      expect(
        await comparisonEvidence(core.reads, {
          'agent': 'pi',
          'key': 'llamacpp',
          'model': 'local',
          ...extra,
        }),
        isEmpty,
      );
    }
  });

  test('inactive and stale setup paths trigger no requests', () async {
    for (final changed in [
      {'agent': 'other'},
      {'active': false},
      {'available': false},
      {'loaded': false},
      {'below_minimum': true},
      {'api': 'other'},
      {'agent_ctx': 0},
      {'model': 'absent'},
      {'endpoint': 'localhost:9090'},
    ]) {
      final evidence = await comparisonSnapshot(
        server,
        {...path, ...changed},
        identity,
        (route) async => fail('Stale connection was probed'),
      );
      expect(evidence, isEmpty);
    }
  });

  test(
    'standalone slot context is not divided twice, clamped to model and agent',
    () async {
      final baseline = await llama();
      expect(baseline['parallel'], 4);
      expect(baseline['context'], 12288);
      expect(
        (await llama(settings: {...path, 'agent_ctx': 8192}))['context'],
        8192,
      );
      expect(
        (await llama(settings: {...path, 'trained_ctx': 4096}))['context'],
        4096,
      );
      expect(await llama(settings: {...path, 'agent_min_ctx': 65536}), isEmpty);
      expect(
        await llama(settings: {...path, 'trained_ctx': null}),
        isNot(contains('context')),
      );
      expect(
        await llama(props: {...properties, 'default_generation_settings': {}}),
        isNot(contains('context')),
      );
    },
  );
  test('standalone identity, load state and slots must agree', () async {
    for (final changed in [
      {'is_sleeping': true},
      {'model_alias': 'other'},
      {'total_slots': 0},
      {'total_slots': '2'},
      {'default_generation_settings': null},
    ]) {
      expect(await llama(props: {...properties, ...changed}), isEmpty);
    }
    expect(await llama(models: [single, single]), isEmpty);
    expect(
      await llama(
        models: [
          single,
          {'id': 'other'},
        ],
      ),
      isEmpty,
    );
  });
  test(
    'router uses existing per-slot setup, never asks it to load a model',
    () async {
      final result = await llama(models: [router]);
      expect(result['context'], 8192);
      expect(result['parallel'], 2);
      for (final state in ['sleeping', 'loading', 'unloaded']) {
        expect(
          await llama(
            models: [
              {
                'id': 'local',
                'status': {'value': state},
              },
            ],
          ),
          isEmpty,
        );
      }
      final unknown = await llama(
        models: [router],
        settings: {...path, 'parallel': null, 'provider_ctx': null},
      );
      expect(unknown.keys, ['stamp']);
    },
  );
  test(
    'Ollama needs an exact local loaded model, never a cloud replica',
    () async {
      final baseline = await running();
      expect(baseline['context'], 4096);
      for (final changed in [
        {'name': 'LOCAL'},
        {'size': 0},
        {'remote_host': 'example'},
        {'remote_model': 'cloud'},
      ]) {
        expect(
          await running(
            models: [
              {...local, ...changed},
            ],
          ),
          isEmpty,
        );
      }
      expect(await running(models: [local, local]), isEmpty);
      final unknown = await running(
        models: [
          {...local, 'context_length': 0},
        ],
        settings: {...path, 'parallel': 'auto'},
      );
      expect(unknown.keys, ['stamp']);
      expect(
        (await running(
          models: [
            {...local, 'digest': 'new'},
          ],
        ))['stamp'],
        isNot(baseline['stamp']),
      );
    },
  );
  test(
    'opaque stamps ignore transient state and notice model, process and binding changes',
    () async {
      final original = await llama();
      expect(original.keys, unorderedEquals(['context', 'parallel', 'stamp']));
      expect(original['stamp'], matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(jsonEncode(original), isNot(contains('private')));
      expect(
        await llama(
          props: {...properties, 'timing': 10},
          settings: {...path, 'measured_ctx': 32768},
        ),
        original,
      );
      for (final changed in [
        await llama(machine: [...identity, 7]),
        await llama(settings: {...path, 'cache_v': 'q8_0'}),
        await llama(props: {...properties, 'model_path': '/changed'}),
        await llama(props: {...properties, 'total_slots': 3}),
      ]) {
        expect(changed['stamp'], isNot(original['stamp']));
      }
    },
  );
}
