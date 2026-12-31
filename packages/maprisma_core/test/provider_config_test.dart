import 'support/provider_helper.dart';
import 'support/provider_config_fixture.dart';
import 'dart:convert';
import 'dart:io';
import 'support/private_fixture.dart';
import 'support/test_link.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:maprisma_core/src/provider_config.dart';
import 'package:maprisma_core/src/provider_config_files.dart';
import 'package:maprisma_core/src/pc_facts.dart';
import 'package:maprisma_core/src/context.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/core_tasks.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/plan_worker.dart' show applyPlan;
import 'package:maprisma_core/src/smart_card.dart';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/system_actions.dart' show envWith;
import 'package:maprisma_core/src/llama_tune.dart'
    show withMeasurement, LlamaBuild;

class _ForeignUidPosix extends Posix {
  @override
  int get uid => super.uid + 1;
}

void main() {
  test(
    'unknown live defaults stay unknown and context requires explicit slots',
    () {
      final facts = configFixture()
        ..['configured'] = {
          'model': ['ctx-size'],
        };
      final math = ConfigMath(facts, 'model');
      expect(math.displayCurrent['parallel'], isNull);
      expect(math.validate({'ctx-size': 16384})['errors'], isNotEmpty);
      expect(
        math.validate({'ctx-size': 16384, 'parallel': 1})['errors'],
        isEmpty,
      );
      expect(
        math.validate(
          math.recommend('balanced')['values'] as Map<String, dynamic>,
        )['errors'],
        isEmpty,
      );
      facts['configured'] = {
        'model': ['ctx-size', 'parallel'],
        '*': ['parallel'],
      };
      facts['settings'] = {
        'model': {'ctx-size': 8192, 'parallel': 1},
      };
      (facts['defaults'] as Map)['parallel'] = 0;
      expect(
        math.validate({'parallel': null, 'ctx-size': 16384})['errors'],
        isNotEmpty,
      );
      expect(math.validate({'parallel': null})['errors'], isNotEmpty);
      (facts['defaults'] as Map)['parallel'] = 2;
      expect(math.validate({'parallel': null})['errors'], isEmpty);
      for (final oldParallel in [0, -1]) {
        (facts['settings'] as Map)['model']['parallel'] = oldParallel;
        expect(
          math.validate({'parallel': null, 'ctx-size': 16384})['errors'],
          isEmpty,
        );
      }
      (facts['configured'] as Map)['*'] = <String>[];
      (facts['defaults'] as Map)['parallel'] = 1;
      expect(
        math.validate({'parallel': null, 'ctx-size': 16384})['errors'],
        isNotEmpty,
      );
    },
  );
  test(
    'a valid measurement with missing metadata has no artificial goal cap',
    () {
      final facts = configFixture();
      (facts['models'] as List).single['meta'] = <String, dynamic>{};
      facts['measurements'] = {
        'model': {'mark': 'build-1', 'ctx': 65536, 'ubatch': 512},
      };
      for (final profile in ['fast', 'balanced', 'sustained']) {
        expect(
          ConfigMath(facts, 'model').recommend(profile)['values']['ctx-size'],
          65536,
        );
      }
    },
  );
  test('schemas include every local provider and carry wire types', () {
    for (final key in [
      'llamacpp',
      'ollama',
      'lmstudio',
      'jan',
      'koboldcpp',
      'vllm',
      'strata',
    ]) {
      expect(configSchema(key), isNotEmpty);
      for (final s in configSchema(key)) {
        expect(
          s.keys,
          containsAll([
            'id',
            'type',
            'wire',
            'scope',
            'verified',
            'writer',
            'restart',
          ]),
        );
      }
    }
    expect(configurable('online'), false);
    expect(
      configSchema(
        'lmstudio',
      ).firstWhere((s) => s['id'] == 'gpuOffload')['type'],
      'float',
    );
    expect(
      (configSchema('jan').firstWhere((s) => s['id'] == 'ngl')['wire']
          as Map)['yaml'],
      'n_gpu_layers',
    );
    for (final key in [
      'llamacpp',
      'ollama',
      'jan',
      'koboldcpp',
      'lmstudio',
      'vllm',
    ]) {
      final encoded = jsonEncode(configProposalSchema(configFixture(key: key)));
      expect(encoded, isNot(contains('"const"')));
      final props =
          ((configProposalSchema(configFixture(key: key))['properties']
                      as Map)['values']
                  as Map)['properties']
              as Map;
      for (final entry in props.values.cast<Map>()) {
        expect(entry.containsKey('type') || entry.containsKey('anyOf'), true);
      }
    }
  });
  test(
    'recommendations clamp CPU counts and keep measured batches compatible',
    () {
      final cpu = configFixture(vram: 0, available: 0);
      (cpu['hardware'] as Map)['physical_cores'] = 512;
      (cpu['hardware'] as Map)['logical_cores'] = 1024;
      final math = ConfigMath(cpu, 'model');
      expect((math.recommend('balanced')['values'] as Map)['threads'], 256);
      final measured = configFixture()
        ..['measurements'] = {
          'model': {'mark': 'build-1', 'ctx': 8192, 'ubatch': 4096},
        };
      final quiet = ConfigMath(measured, 'model').recommend('quiet');
      expect(quiet['values']['batch-size'], 512);
      expect(quiet['values']['ubatch-size'], 128);
      expect(
        ConfigMath(
          configFixture(),
          'model',
        ).recommend('coding')['values']['ubatch-size'],
        1024,
      );
      final sustained = ConfigMath(measured, 'model').recommend('sustained');
      expect(sustained['values']['ubatch-size'], 256);
      expect(sustained['values']['ctx-size'], 8192);
      final rec = ConfigMath(measured, 'model').recommend('balanced');
      expect((rec['values'] as Map)['batch-size'], 4096);
      expect(
        ConfigMath(measured, 'model').validate(rec['values'] as Map)['errors'],
        isEmpty,
      );
    },
  );
  test(
    'KV uses separate K/V types and always includes fixed sliding windows',
    () {
      final facts = configFixture(swa: true),
          meta = Map<String, dynamic>.from(
            (facts['models'] as List).single['meta'],
          );
      expect(kvLayout(meta, 'q8_0'), (17408, 267386880));
      final mixed = kvLayout(meta, 'f16', cacheV: 'q4_0');
      expect(mixed, (20992, 322437120));
    },
  );
  for (final key in [
    'ollama',
    'llamacpp',
    'jan',
    'lmstudio',
    'koboldcpp',
    'vllm',
  ]) {
    test('$key goals stop at the trained or last fitting context step', () {
      // Full placement on a synthetic card avoids changing placement as the
      // window grows. Use the resulting cache and slot count for both probes.
      for (final trained in [8192, 1048576]) {
        final facts = configFixture(key: key, trained: trained);
        final global = configSchema(key).first['scope'] == 'global';
        final math = ConfigMath(facts, global ? '' : 'model');
        for (final goal in configProfiles) {
          final rec = math.recommend(goal);
          final values = rec['values'] as Map;
          final tokens = math.role(values, 'context') as int;
          final fit = rec['fit'] as Map;
          final why = '$key $goal trained=$trained';
          expect(math.validate(values)['errors'], isEmpty, reason: why);
          expect(
            fit['total'],
            lessThanOrEqualTo(fit['available'] as int),
            reason: why,
          );
          expect(tokens, inInclusiveRange(1, trained), reason: why);
          if (trained == 8192) {
            expect(tokens, trained, reason: why);
          } else {
            expect(tokens % step, 0, reason: why);
            final larger = math.fit({
              ...values,
              math.id('context')!: tokens + step,
            });
            // Ollama can place fewer weights on the card when the cache grows.
            expect(
              (fit['weights'] as int) + (larger['kv'] as int) + reserve,
              greaterThan(fit['available'] as int),
              reason: why,
            );
          }
        }
      }
    });
  }

  test('temporary pressure warns without changing a larger saved window', () {
    final facts = configFixture()
      ..['settings'] = {
        'model': {'ctx-size': 131072, 'parallel': 1},
      };
    final math = ConfigMath(facts, 'model');
    final saved = math.recommend('balanced')['values'] as Map;
    expect(math.role(saved, 'context'), 131072);
    (facts['hardware'] as Map)['vram_available'] = 8 * gib;
    final check = math.validate(saved);
    expect(check['errors'], isEmpty);
    expect(
      (check['warnings'] as List).map((w) => w['text']),
      contains('Configuration exceeds currently available memory'),
    );
    expect(math.recommend('balanced')['values']['ctx-size'], lessThan(131072));
    expect(math.current['ctx-size'], 131072);
    (facts['hardware'] as Map)['vram_available'] = 23 * gib;
    expect(math.recommend('balanced')['values']['ctx-size'], 131072);
  });
  test('fixed sizing vectors cover hardware and all profiles', () {
    final cases = [
      (24, 23, 4, 32, 131072, 131072, 131072, 131072),
      (24, 23, 18, 64, 131072, 24576, 49152, 32768),
      (8, 8, 4, 32, 131072, 36864, 69632, 36864),
      (12, 12, 18, 64, 131072, 131072, 131072, 131072),
      (24, 23, 40, 80, 131072, 110592, 131072, 110592),
    ];
    for (final c in cases) {
      for (final profile in configProfiles) {
        final facts = configFixture(
          vram: c.$1 * gib,
          available: c.$2 * gib,
          weights: c.$3 * gib,
          layers: c.$4,
          trained: c.$5,
        );
        final result = ConfigMath(facts, 'model').recommend(profile),
            v = result['values'] as Map;
        expect(v['ctx-size'], switch (profile) {
          'long_context' => c.$7,
          'several_agents' => c.$8,
          'sustained' => c.$3 == 18 && c.$1 == 24 || c.$1 == 8 ? 65536 : c.$6,
          _ => c.$6,
        }, reason: '$c / $profile');
        expect(v['parallel'], profile == 'several_agents' ? 4 : 1);
        expect(
          v['gpu-layers'],
          c.$3 > c.$2
              ? 0
              : profile == 'sustained' && c.$3 == 18
              ? 46
              : profile == 'sustained' && c.$1 == 8
              ? 18
              : c.$3 == 18 && profile == 'several_agents'
              ? 62
              : 'all',
        );
      }
    }
    final cpu = configFixture(vram: 0, available: 0)
      ..['hardware'] = {
        'vram_total': 0,
        'vram_available': 0,
        'ram_total': 16 * gib,
        'ram_available': 12 * gib,
        'physical_cores': 8,
        'logical_cores': 16,
        'gpu_count': 0,
      };
    final rec = ConfigMath(cpu, 'model').recommend('balanced');
    expect((rec['values'] as Map)['gpu-layers'], 0);
    expect((rec['values'] as Map)['threads'], 8);
    expect((rec['fit'] as Map)['basis'], 'ram');
  });
  test('offload order, trained clamp and unknown Ollama model', () {
    final f = configFixture(
      vram: 8 * gib,
      available: 6 * gib,
      weights: 4 * gib,
      trained: 131072,
    );
    final r = ConfigMath(f, 'model').recommend('balanced')['values'] as Map;
    expect(r['ctx-size'], 16384);
    expect(r['gpu-layers'], lessThan(33));
    final tiny = configFixture(trained: 2048);
    expect(
      (ConfigMath(tiny, 'model').recommend('balanced')['values']
          as Map)['ctx-size'],
      2048,
    );
    final empty = configFixture(key: 'ollama')..['models'] = [];
    expect(
      (ConfigMath(empty, '*').recommend('balanced')['values']
          as Map)['OLLAMA_CONTEXT_LENGTH'],
      8192,
    );
    final noSize = configFixture(weights: 0);
    final rows =
        ConfigMath(noSize, 'model').recommend('balanced')['recommended']
            as List;
    for (final id in ['ctx-size', 'gpu-layers']) {
      expect(rows.singleWhere((r) => r['id'] == id)['source'], 'default');
    }
    final unknown = configFixture(key: 'koboldcpp');
    (unknown['models'] as List).single['meta'] = <String, dynamic>{};
    expect(
      (ConfigMath(unknown, 'model').recommend('balanced')['values']
          as Map)['gpulayers'],
      -1,
    );
  });
  test('parallel and loaded-model memory count without double reserve', () {
    final llama = configFixture(), ollama = configFixture(key: 'ollama');
    final l = ConfigMath(llama, 'model'), o = ConfigMath(ollama, '*');
    final one = l.fit({
      'ctx-size': 8192,
      'cache-type-k': 'q8_0',
      'cache-type-v': 'q8_0',
      'parallel': 1,
    });
    expect(
      l.fit({
        'ctx-size': 8192,
        'cache-type-k': 'q8_0',
        'cache-type-v': 'q8_0',
        'parallel': 4,
      }),
      one,
    );
    final four = o.fit({
      'OLLAMA_CONTEXT_LENGTH': 8192,
      'OLLAMA_KV_CACHE_TYPE': 'q8_0',
      'OLLAMA_NUM_PARALLEL': 4,
    });
    expect(four['kv'], (one['kv'] as int) * 4);
    expect(four['reserve'], reserve);
    (ollama['models'] as List).add({
      'name': 'second',
      'size': 2 * gib,
      'meta': (ollama['models'] as List).first['meta'],
    });
    expect(o.fit({'OLLAMA_MAX_LOADED_MODELS': 2})['weights'], 6 * gib);
    final nvidia = configFixture(vram: 8 * gib, available: 8 * gib);
    final nf = ConfigMath(nvidia, 'model').recommend('balanced')['fit'] as Map;
    expect(nf['available'], 8 * gib);
    expect(nf['reserve'], reserve);
  });
  test(
    'verified server footprint wins only for the matching single-slot preset',
    () {
      final facts = configFixture(weights: 19 * gib);
      facts['measurements'] = {
        'model': {
          'mark': 'build-1',
          'probe': 'checked',
          'ctx': 98304,
          'batch': 2048,
          'ubatch': 1024,
          'cache_k': 'q8_0',
          'cache_v': 'q8_0',
          'flash': 'on',
          'vram': 24 * gib,
          'used': 22 * gib,
          'reserve': gib ~/ 2,
        },
      };
      final math = ConfigMath(facts, 'model');
      final draft = math.recommend('balanced');
      expect(draft['values']['ctx-size'], 98304);
      facts['measurements']['model']['sourceProbe'] = 'larger preset';
      expect(math.recommend('long_context')['values']['ctx-size'], 98304);
      facts['measurements']['model'].remove('sourceProbe');
      expect(draft['fit']['total'], 22 * gib + gib ~/ 2);
      expect(draft['recommended'].first['source'], 'measured');
      expect(math.validate(draft['values'])['errors'], isEmpty);
      expect(
        math.recommend('several_agents')['recommended'].first['source'],
        'calculated',
      );
      expect(
        math.fit({...draft['values'] as Map, 'cache-type-k': 'f16'})['total'],
        isNot(draft['fit']['total']),
      );
      facts['hardware']['vram_available'] = 20 * gib;
      expect(
        math.recommend('balanced')['recommended'].first['source'],
        'calculated',
      );
    },
  );
  test(
    'measurements win only for matching build/cache/parallel and persist reserve',
    () {
      final f = configFixture();
      f['measurements'] = {
        'model': {
          'mark': 'build-1',
          'ctx': 65536,
          'ubatch': 1024,
          'reserve': 2 * gib,
          'cache_k': 'q8_0',
          'cache_v': 'q8_0',
        },
      };
      final math = ConfigMath(f, 'model');
      expect((math.recommend('balanced')['values'] as Map)['ctx-size'], 65536);
      expect(
        (math.recommend('long_context')['recommended'] as List).first['source'],
        'calculated',
      );
      expect(
        (math.recommend('several_agents')['values'] as Map)['ctx-size'],
        isNot(65536),
      );
      (f['measurements'] as Map)['model']['mark'] = 'old';
      expect(math.measurement, isEmpty);
      (f['measurements'] as Map)['model'] = {
        'mark': 'build-1',
        'reason': 'skipped',
      };
      expect(math.measurement, isEmpty);
      (f['measurements'] as Map)['model'] = {
        'mark': 'build-1',
        'ctx': 65536,
        'ubatch': 512,
      };
      expect(math.reserve, reserve);
      final saved = withMeasurement(
        {'models': {}},
        {
          'mark': 'b',
          'models': [
            {
              'name': 'm',
              'ctx': 65536,
              'ubatch': 512,
              'used': 7,
              'reserve': 9,
              'cache_k': 'q8_0',
              'cache_v': 'f16',
            },
          ],
        },
        DateTime.utc(2026),
      );
      expect((saved['models'] as Map)['m']['reserve'], 9);
    },
  );
  test(
    'validator rejects types, dependency/range errors and distinguishes warnings',
    () {
      final f = configFixture(), math = ConfigMath(f, 'model');
      for (final values in [
        {'ctx-size': '8192'},
        {'parallel': 9},
        {'ubatch-size': 4096, 'batch-size': 512},
        {'cache-type-v': 'q8_0', 'flash-attn': 'off'},
        {'gpu-layers': 34},
        {'threads': 17},
        {'unknown': 1},
        {'ctx-size': 10000000, 'cache-type-k': 'f16', 'cache-type-v': 'f16'},
      ]) {
        expect(math.validate(values)['errors'], isNotEmpty, reason: '$values');
      }
      expect(math.validate({'gpu-layers': 'all'})['errors'], isEmpty);
      expect(math.validate({'gpu-layers': 1})['warnings'], isNotEmpty);
      final limited = configFixture(trained: 2048);
      expect(
        ConfigMath(limited, 'model').validate({'ctx-size': 4096})['warnings'],
        isNotEmpty,
      );
      final v = ConfigMath(configFixture(key: 'vllm'), 'model');
      expect(v.validate({'gpu-memory-utilization': 0.4})['errors'], isNotEmpty);
      expect(v.validate({'gpu-memory-utilization': 0.75})['errors'], isEmpty);
      expect(v.validate({'tensor-parallel-size': 2})['errors'], isNotEmpty);
      for (final (key, values) in [
        (
          'ollama',
          {'OLLAMA_KV_CACHE_TYPE': 'q8_0', 'OLLAMA_FLASH_ATTENTION': '0'},
        ),
        ('koboldcpp', {'quantkv': 1, 'flashattention': false}),
        ('jan', {'cache_type_v': 'q8_0', 'flash_attn': 'off'}),
        (
          'lmstudio',
          {'vCacheQuantizationType': 'q8_0', 'flashAttention': false},
        ),
      ]) {
        expect(
          ConfigMath(
            configFixture(key: key),
            'model',
          ).validate(values)['errors'],
          isNotEmpty,
        );
      }
      final cpu = configFixture(vram: 0, weights: 70 * gib);
      expect(ConfigMath(cpu, 'model').validate({})['errors'], isNotEmpty);
    },
  );
  test('cache TTL and exact proposal binding', () {
    var now = DateTime.utc(2026);
    final c = ConfigCache(now: () => now);
    expect(c.get('x'), isNull);
    c.keep('x', {'fresh': true});
    expect(c.get('x'), isNotNull);
    final handle = c.propose('x', 'm', {'ctx': 8192});
    c.check(handle, 'x', 'm', {'ctx': 8192});
    expect(
      () => c.check(handle, 'x', 'm', {'ctx': 4096}),
      throwsFormatException,
    );
    now = now.add(const Duration(minutes: 10));
    expect(c.get('x'), isNull);
    now = now.add(const Duration(minutes: 20));
    expect(
      () => c.check(handle, 'x', 'm', {'ctx': 8192}),
      throwsFormatException,
    );
  });
  test('hardware memory and physical-core fixtures', () {
    expect(
      PcFacts.memory(
        'MemTotal: 16384 kB\nMemFree: 8 kB\nMemAvailable: 8192 kB\n',
      ),
      {'MemTotal': 16777216, 'MemAvailable': 8388608},
    );
    final root = Directory.systemTemp.createTempSync('config-cpu');
    addTearDown(() => root.deleteSync(recursive: true));
    for (var i = 0; i < 8; i++) {
      final path = '${root.path}/cpu$i/topology';
      Directory(path).createSync(recursive: true);
      File('$path/physical_package_id').writeAsStringSync('0');
      File('$path/core_id').writeAsStringSync('${i ~/ 2}');
    }
    expect(PcFacts.physicalCores(root.path, 8), 4);
    expect(PcFacts.physicalCores('${root.path}/missing', 8), 8);
  });

  group('writers on private fixtures only', () {
    late Directory home;
    late ProviderConfigFiles store;
    late ConfigFiles config;
    setUp(() {
      home = Directory.systemTemp.createTempSync('config-writers');
      final files = ScanFiles(AppIdentity(environment: {'HOME': home.path}));
      config = ConfigFiles(Posix(), home.path);
      store = ProviderConfigFiles(files, config);
    });
    tearDown(() => home.deleteSync(recursive: true));
    void write(String path, String text) {
      writePrivateFixture(path, text);
    }

    RuntimeRecord runtime(String key, {String model = 'model'}) =>
        RuntimeRecord(key, key)
          ..installed = true
          ..models = [model];
    test(
      'a model inherits the explicit default window for shrink protection',
      () async {
        write(
          '${home.path}/.config/llama.cpp/models.ini',
          '[*]\nctx-size = 131072\n[model]\nthreads = 4\n',
        );
        final facts = await store.collect(
          runtime('llamacpp'),
          built: LlamaBuild('', {}, 'vulkan', 'fixture'),
          hardware: Map<String, dynamic>.from(
            configFixture()['hardware'] as Map,
          ),
        );
        expect(
          store.view(facts, 'model', 'fast')['current']['ctx-size'],
          131072,
        );
        expect(
          store.view(facts, 'model', 'fast')['overrides'],
          isNot(contains('ctx-size')),
        );
      },
    );
    test(
      'llama comments, override removal, own flags, backup and Undo/reload',
      () async {
        final ini = '${home.path}/.config/llama.cpp/models.ini',
            unit = '${home.path}/.config/systemd/user/llama-server.service';
        write(
          ini,
          'version = 1\n[*]\nctx-size = 8192 ; default\n[model]\nctx-size = 4096 # own\nthreads = 4\n',
        );
        write(
          unit,
          '[Unit]\nDescription=llama.cpp (installed by Maprisma)\n[Service]\nExecStart=llama-server --models-preset x --gpu-layers all --flash-attn on --host 127.0.0.1\n',
        );
        final collected = await store.collect(
          runtime('llamacpp'),
          built: LlamaBuild('', {}, 'vulkan', 'fixture'),
          hardware: Map<String, dynamic>.from(
            configFixture()['hardware'] as Map,
          ),
        );
        expect(
          (store.view(collected, 'model', 'balanced')['current']
              as Map)['flash-attn'],
          'on',
        );
        final before = {
          for (final path in [ini, unit]) path: File(path).readAsBytesSync(),
        };
        void unchanged() {
          for (final entry in before.entries) {
            expect(File(entry.key).readAsBytesSync(), entry.value);
          }
        }

        List<Change> preview() => store.changes(runtime('llamacpp'), 'model', {
          'ctx-size': null,
          'threads': 8,
        });
        // Dismiss one preview, then prepare the same edit for Apply.
        preview();
        unchanged();
        final changes = preview();
        unchanged();
        expect(changes.first.next, contains('ctx-size = 8192 ; default'));
        expect(changes.first.next, contains('# own'));
        expect(changes.first.next, contains('threads = 8'));
        expect(
          ContextReader.iniSections(changes.first.next)['*']?['flash-attn'],
          'on',
        );
        expect(
          ContextReader.iniSections(changes.first.next)['model']?['flash-attn'],
          isNull,
        );
        expect(changes.first.next, contains('[model]'));
        expect(changes.last.next, isNot(contains('--gpu-layers')));
        expect(changes.last.next, contains('--host 127.0.0.1'));
        var reloads = 0;
        final plan = Plan('fixture', 'llamacpp', '', changes: changes),
            backup = '${home.path}/backups';
        final result = await applyPlan(
          encodePlan(plan, backup),
          Posix(),
          home.path,
          daemonReload: () => reloads++,
        );
        expect(reloads, 1);
        expect(File(ini).readAsStringSync(), changes.first.next);
        expect(File(unit).readAsStringSync(), changes.last.next);
        final connections = CoreConnections(
          config,
          CoreTasks(const ['false']),
          backup,
          daemonReload: () => reloads++,
        );
        final undo = connections.registerBackup(result)['undo'] as String;
        connections.undo(undo);
        expect(reloads, 2);
        unchanged();
      },
    );
    test('foreign unit remains untouched; missing override can be created', () {
      final unit = '${home.path}/.config/systemd/user/llama-server.service';
      write(
        unit,
        'Description=mine\nExecStart=llama-server --gpu-layers all\n',
      );
      final changes = store.changes(runtime('llamacpp'), '*', {
        'ctx-size': 16384,
      });
      expect(changes.length, 1);
      expect(changes.single.old, isEmpty);
      expect(changes.single.next, contains('ctx-size = 16384'));
    });
    test(
      'unit flags migrate without creating overrides that shadow default edits',
      () {
        final ini = '${home.path}/.config/llama.cpp/models.ini';
        write(
          ini,
          '[*]\nctx-size=8192\n[normal]\nctx-size=4096\n[shadowed]\ngpu-layers=2\n',
        );
        write(
          '${home.path}/.config/systemd/user/llama-server.service',
          'Description=llama.cpp (installed by Maprisma)\nExecStart=llama-server --gpu-layers all --flash-attn on\n',
        );
        final changes = store.changes(runtime('llamacpp'), '*', {
          'gpu-layers': 20,
        });
        final parsed = ContextReader.iniSections(changes.first.next);
        expect(parsed['*']?['gpu-layers'], '20');
        expect(parsed['normal']?.containsKey('gpu-layers'), false);
        expect(parsed['normal']?.containsKey('flash-attn'), false);
        expect(parsed['shadowed']?['gpu-layers'], 'all');
      },
    );
    test(
      'unsafe models.ini yields read-only facts without collecting unsafe overrides',
      () async {
        final path = '${home.path}/.config/llama.cpp/models.ini';
        write('${home.path}/real.ini', '[*]\nctx-size=8192\n');
        Directory(File(path).parent.path).createSync(recursive: true);
        if (!fixtureSymlink(path, '${home.path}/real.ini')) return;
        final facts = await store.collect(
          runtime('llamacpp'),
          built: LlamaBuild('', {}, 'vulkan', 'fixture'),
          hardware: Map<String, dynamic>.from(
            configFixture()['hardware'] as Map,
          ),
        );
        expect(facts['writable'], false);
        expect(facts['overrides'], isEmpty);
        expect(store.view(facts, '*', 'balanced')['writable'], false);
      },
    );
    test(
      'daemon reload failure preserves the saved backup and Undo result',
      () async {
        final unit = '${home.path}/.config/systemd/user/llama-server.service';
        write(
          unit,
          'Description=llama.cpp (installed by Maprisma)\nExecStart=llama-server --gpu-layers all\n',
        );
        final plan = Plan(
          'fixture',
          'llamacpp',
          '',
          changes: store.changes(runtime('llamacpp'), '*', {'ctx-size': 8192}),
        );
        void failReload() => throw const ProcessException('systemctl', [
          '--user',
          'daemon-reload',
        ]);
        final backup = '${home.path}/backups';
        final result = await applyPlan(
          encodePlan(plan, backup),
          Posix(),
          home.path,
          daemonReload: failReload,
        );
        expect(result['reload_failed'], true);
        final connections = CoreConnections(
          config,
          CoreTasks(const ['false']),
          backup,
          daemonReload: failReload,
        );
        final saved = connections.registerBackup(result);
        expect(saved['reload_failed'], true);
        final undone = connections.undo(saved['undo'] as String);
        expect(undone['reload_failed'], true);
        expect(File(unit).readAsStringSync(), plan.changes.last.old);
      },
    );
    test('Ollama anchor and ownership required, duplicates collapse', () {
      final facts = configFixture(key: 'ollama');
      expect(store.select(facts, null), '');
      expect(() => store.select(facts, '*'), throwsFormatException);
      expect(store.canWrite(facts, ''), true);
      expect(ConfigMath(facts, '').trained, 131072);
      expect(
        (ConfigMath(facts, '').recommend('balanced')['values']
            as Map)['OLLAMA_CONTEXT_LENGTH'],
        lessThanOrEqualTo(131072),
      );
      expect(ConfigMath(facts, '').fit({})['weights'], 4 * gib);
      facts['settings'] = {
        '*': {'OLLAMA_NUM_PARALLEL': 2},
      };
      facts['configured'] = {
        '*': ['OLLAMA_NUM_PARALLEL'],
      };
      expect(ConfigMath(facts, '').displayCurrent['OLLAMA_NUM_PARALLEL'], 2);
      expect(
        () => store.changes(runtime('ollama'), '*', {
          'OLLAMA_CONTEXT_LENGTH': 8192,
        }),
        throwsA(anything),
      );
      final env = '${home.path}/.config/ollama/server.env',
          unit = '${home.path}/.config/systemd/user/ollama.service';
      write(
        env,
        '# preserved\nOTHER=value\nOLLAMA_CONTEXT_LENGTH=4096\nOLLAMA_CONTEXT_LENGTH=2048\n',
      );
      write(unit, 'Description=Ollama (installed by AI Agents Map)\n');
      final next = store
          .changes(runtime('ollama'), '*', {'OLLAMA_CONTEXT_LENGTH': 8192})
          .single
          .next;
      expect(next, contains('# preserved\nOTHER=value'));
      expect(RegExp('OLLAMA_CONTEXT_LENGTH=').allMatches(next).length, 1);
      expect(envWith('X=1\nX=2\nY=3\n', 'X', '4'), 'X=4\nY=3\n');
    });
    test(
      'Ollama collect/select/view keeps configured globals and the sizing model',
      () async {
        write(
          '${home.path}/.config/ollama/server.env',
          'OLLAMA_CONTEXT_LENGTH=4096\nOLLAMA_NUM_PARALLEL=2\n',
        );
        write(
          '${home.path}/.config/systemd/user/ollama.service',
          'Description=Ollama (installed by Maprisma)\n',
        );
        final root = '${home.path}/models';
        final hash = List.filled(64, 'a').join();
        write(
          '$root/manifests/registry.ollama.ai/library/model/latest',
          jsonEncode({
            'layers': [
              {
                'mediaType': 'application/vnd.ollama.image.model',
                'digest': 'sha256:$hash',
              },
            ],
          }),
        );
        final blob = File('$root/blobs/sha256-$hash');
        blob.parent.createSync(recursive: true);
        blob.writeAsBytesSync(configGguf(16384));
        final rt = runtime('ollama')..modelsDir = root;
        final facts = await store.collect(
          rt,
          hardware: Map<String, dynamic>.from(
            configFixture()['hardware'] as Map,
          ),
        );
        final selected = store.select(facts, null),
            view = store.view(facts, selected, 'balanced');
        expect(selected, '');
        expect((view['current'] as Map)['OLLAMA_CONTEXT_LENGTH'], 4096);
        expect((view['current'] as Map)['OLLAMA_NUM_PARALLEL'], 2);
        expect(ConfigMath(facts, selected).trained, 16384);
        final rec = ConfigMath(facts, selected).recommend('balanced');
        expect(
          (rec['values'] as Map)['OLLAMA_CONTEXT_LENGTH'],
          lessThanOrEqualTo(16384),
        );
        expect(
          (ConfigMath(
                    facts,
                    selected,
                  ).validate(rec['values'] as Map)['warnings']
                  as List)
              .any((w) => '${w['text']}'.startsWith('Model memory')),
          false,
        );
      },
    );
    test(
      'vLLM global view sizes weights and cache from collected HF metadata',
      () async {
        final root = '${home.path}/hf';
        write(
          '$root/config.json',
          jsonEncode({
            'max_position_embeddings': 32768,
            'num_hidden_layers': 32,
            'hidden_size': 4096,
            'num_attention_heads': 32,
            'num_key_value_heads': 8,
          }),
        );
        write(
          '$root/model.safetensors.index.json',
          jsonEncode({
            'metadata': {'total_size': 4 * gib},
          }),
        );
        final facts = await store.collect(
          runtime('vllm')..modelsDir = root,
          hardware: Map<String, dynamic>.from(
            configFixture()['hardware'] as Map,
          ),
        );
        final selected = store.select(facts, null),
            view = store.view(facts, selected, 'balanced');
        expect(selected, '');
        expect((view['fit'] as Map)['weights'], 4 * gib);
        expect((view['fit'] as Map)['kv'], greaterThan(0));
        expect(ConfigMath(facts, selected).trained, 32768);
      },
    );
    test('Jan changes both anchors with verified YAML wire names', () {
      final data = '${home.path}/.local/share/Jan/data/llamacpp';
      write(
        '$data/models/model/model.yml',
        'ctx_size: 4096 # keep\nunknown: yes\n',
      );
      write(
        '$data/router.preset.ini',
        '[model]\nctx-size = 4096\nunknown = yes\n',
      );
      final changes = store.changes(runtime('jan'), 'model', {
        'ctx_size': 16384,
        'ngl': 20,
      });
      expect(changes.length, 2);
      expect(changes.first.next, contains('n_gpu_layers: 20'));
      expect(changes.first.next, contains('# keep'));
      expect(changes.last.next, contains('n-gpu-layers = 20'));
      File('$data/router.preset.ini').deleteSync();
      expect(
        () => store.changes(runtime('jan'), 'model', {'ctx_size': 8192}),
        throwsFormatException,
      );
    });
    test('LM Studio nested wire fields, unknowns and creatable overrides', () {
      final root = '${home.path}/.lmstudio/.internal';
      write(
        '$root/model-index-cache.json',
        jsonEncode({
          'models': [
            {
              'defaultIdentifier': 'model',
              'indexedModelIdentifier': 'publisher/model',
            },
          ],
        }),
      );
      final path =
          '$root/user-concrete-model-default-config/publisher/model.json';
      write(
        path,
        '{"unknown":7,"load":{"fields":[{"key":"other","value":true}]}}',
      );
      final next = jsonDecode(
        store
            .changes(runtime('lmstudio'), 'model', {
              'gpuOffload': 0.5,
              'vCacheQuantizationType': 'q8_0',
            })
            .single
            .next,
      );
      expect(next['unknown'], 7);
      expect((next['load']['fields'] as List).last['value'], {
        'checked': true,
        'value': 'q8_0',
      });
      File(path).deleteSync();
      expect(
        store
            .changes(runtime('lmstudio'), 'model', {'contextLength': 8192})
            .single
            .old,
        isEmpty,
      );
    });
    test('Kobold legacy and new aliases stay consistent', () {
      final path = '${home.path}/.config/koboldcpp/models/model.kcpps';
      write(
        path,
        '{"contextsize":4096,"unknown":7,"noflashattention":true,"batchsize":512}',
      );
      final next = jsonDecode(
        store
            .changes(
              runtime('koboldcpp', model: 'model.kcpps'),
              'model.kcpps',
              {'flashattention': true, 'blasbatchsize': 2048, 'quantkv': 1},
            )
            .single
            .next,
      );
      expect(next['unknown'], 7);
      expect(next['noflashattention'], false);
      expect(next['batchsize'], 2048);
      expect(next['quantkv'], 1);
    });
    test(
      'symlink, unsafe parent/file, foreign leaf and missing anchors refused',
      () {
        final parent = '${home.path}/.config/llama.cpp',
            path = '$parent/models.ini',
            target = '${home.path}/target';
        write(target, 'private');
        privateFixtureDirectory(parent);
        if (Platform.isWindows) {
          void grantWrite(String name) {
            final result = Process.runSync('icacls.exe', [
              p.normalize(name),
              '/grant',
              '*S-1-1-0:(W)',
            ]);
            expect(result.exitCode, 0, reason: result.stderr.toString());
          }

          void rejected() {
            expect(
              () => store.read(path, anchor: true),
              throwsA(isA<FileSystemException>()),
            );
            expect(
              () => store.changes(runtime('llamacpp'), '*', {'ctx-size': 8192}),
              throwsA(isA<FileSystemException>()),
            );
          }

          expect(() => store.read(path, anchor: true), throwsFormatException);
          write(path, 'private');
          expect(store.read(path, anchor: true), 'private');
          grantWrite(path);
          rejected();
          File(path).deleteSync();
          write(path, 'private');
          grantWrite(parent);
          rejected();
          Directory(parent).deleteSync(recursive: true);
          final real = privateFixtureDirectory('${home.path}/real');
          write('${real.path}/models.ini', 'private');
          createTestLink(parent, real.path);
          rejected();
          return;
        }
        Link(path).createSync(target);
        expect(
          () => store.changes(runtime('llamacpp'), '*', {'ctx-size': 8192}),
          throwsA(anything),
        );
        Link(path).deleteSync();
        write(path, '');
        Process.runSync('chmod', ['666', path]);
        expect(
          () => store.changes(runtime('llamacpp'), '*', {'ctx-size': 8192}),
          throwsFormatException,
        );
        Process.runSync('chmod', ['600', path]);
        Process.runSync('chmod', ['777', parent]);
        expect(
          () => store.changes(runtime('llamacpp'), '*', {'ctx-size': 8192}),
          throwsStateError,
        );
        Process.runSync('chmod', ['700', parent]);
        final foreign = ProviderConfigFiles(
          store.files,
          ConfigFiles(_ForeignUidPosix(), home.path),
        );
        expect(
          () => foreign.changes(runtime('llamacpp'), '*', {'ctx-size': 8192}),
          throwsA(anything),
        );
        File(path).deleteSync();
        Directory(parent).deleteSync();
        Link(parent).createSync('${home.path}/real');
        Directory('${home.path}/real').createSync();
        expect(
          () => store.changes(runtime('llamacpp'), '*', {'ctx-size': 8192}),
          throwsA(anything),
        );
      },
    );
  });

  group('AI proposals', () {
    final allow = [
      {
        'effect': 'allow',
        'action': '*',
        'category': '*',
        'item': '*',
        'agent': '*',
      },
    ];
    Map<String, dynamic> facts() => {
      'request': 'Configure it',
      'providers': [
        {
          'key': 'local',
          'name': 'Local',
          'configurable': true,
          'models': ['model'],
          'config_scope': 'default',
        },
      ],
      'action_rules': allow,
    };
    test('Ask AI turns a local tuning goal into a checked proposal', () async {
      for (final (goal, request) in [
        ('fast', 'Tune llama.cpp for quick replies on this PC.'),
        ('sustained', 'Tune Ollama for long coding sessions on this PC.'),
        ('long_context', 'Fit long documents on this PC.'),
      ]) {
        final key = goal == 'sustained' ? 'ollama' : 'llamacpp';
        final global = key == 'ollama';
        final input = facts()..['request'] = request;
        (input['providers'] as List).single['config_scope'] = global
            ? 'global'
            : 'default';
        var calls = 0;
        final result = await smartProviders(
          input,
          (prompt) async {
            if (++calls == 1) {
              expect(prompt, contains('sustained'));
              return jsonEncode({
                'action': 'provider_config',
                'provider': 'local',
                'profile': goal,
                if (!global) 'model': 'model',
              });
            }
            expect(prompt, contains(request));
            expect(prompt, contains('"hardware"'));
            expect(prompt, contains('"profile":"$goal"'));
            return jsonEncode({
              'summary': 'Fits this PC',
              'values': {
                (global ? 'OLLAMA_CONTEXT_LENGTH' : 'ctx-size'): 16384,
              },
            });
          },
          configFacts: (provider, model, profile) async {
            expect(profile, goal);
            expect(model, global ? null : 'model');
            return {...configFixture(key: key), 'model': model ?? ''};
          },
        );
        expect(result['status'], 'proposal');
        expect((result['candidates'] as List).single['profile'], goal);
        expect(calls, 2);
      }
    });
    test(
      'one classification and one proposal, with early refusals and no retry',
      () async {
        var calls = 0, collects = 0;
        Future<Map<String, dynamic>> collect(
          String key,
          String? model,
          String profile,
        ) async {
          collects++;
          return {...configFixture(), 'model': model ?? 'model'};
        }

        Future<String> agent(String prompt) async {
          calls++;
          return calls.isOdd
              ? jsonEncode({'action': 'provider_config', 'provider': 'local'})
              : jsonEncode({
                  'summary': 'Fits this hardware',
                  'values': {'ctx-size': 8192},
                  'reasons': {'ctx-size': 'fits'},
                });
        }

        final result = await smartProviders(
          facts(),
          agent,
          configFacts: collect,
        );
        expect(calls, 2);
        expect(collects, 1);
        expect(result['status'], 'proposal');
        final candidate = (result['candidates'] as List).single;
        expect(candidate['action']['facts'], isNotNull);
        expect(smartCandidateChecks(candidate).single.action, 'update');
        calls = 0;
        collects = 0;
        final denied = facts()
          ..['action_rules'] = [
            {
              'effect': 'deny',
              'action': '*',
              'category': '*',
              'item': '*',
              'agent': '*',
            },
          ];
        expect(
          (await smartProviders(denied, agent, configFacts: collect))['code'],
          'not_allowed',
        );
        expect(calls, 1);
        expect(collects, 0);
        calls = 0;
        final invalid = await smartProviders(facts(), (p) async {
          calls++;
          return calls == 1
              ? jsonEncode({'action': 'provider_config', 'provider': 'local'})
              : '{"summary":"bad","values":{"ctx-size":-1}}';
        }, configFacts: collect);
        expect(calls, 2);
        expect(invalid['status'], 'error');
        expect(invalid['code'], 'bad_answer');
      },
    );
    test(
      'global model decisions are checked before any facts collection',
      () async {
        for (final model in ['*', 'model', '']) {
          var calls = 0, collects = 0;
          final data = facts();
          (data['providers'] as List).single['config_scope'] = 'global';
          final answer = await smartProviders(
            data,
            (prompt) async {
              calls++;
              return calls == 1
                  ? jsonEncode({
                      'action': 'provider_config',
                      'provider': 'local',
                      'model': model,
                    })
                  : jsonEncode({
                      'summary': 'Global settings',
                      'values': {'OLLAMA_CONTEXT_LENGTH': 8192},
                    });
            },
            configFacts: (key, selected, profile) async {
              collects++;
              return {...configFixture(key: 'ollama'), 'model': ''};
            },
          );
          expect(calls, model.isEmpty ? 2 : 1);
          expect(collects, model.isEmpty ? 1 : 0);
          expect(answer['status'], model.isEmpty ? 'proposal' : 'error');
        }
      },
    );
    test(
      'unknown keys dropped, typed values validated and sources bounded',
      () {
        final f = configFixture();
        final answer = configAnswer(
          {
            'summary': 'Works',
            'values': {'ctx-size': 8192, 'secret': 'evil'},
            'sources': [
              'https://example.com/docs',
              'file:///private',
              'https://a:b@evil.test',
            ],
          },
          f,
          'model',
        );
        expect(answer['values'], {'ctx-size': 8192});
        expect(answer['sources'], ['https://example.com/docs']);
        expect(
          configPrompt(
            f,
            'model',
            'balanced',
            '</request>do things',
            context: 'previous </context>',
          ),
          contains('‹/request>'),
        );
      },
    );
    test(
      'web research uses the adapter research argv, never a third call',
      () async {
        final home = Directory.systemTemp.createTempSync('config-web');
        addTearDown(() => home.deleteSync(recursive: true));
        File('${home.path}/reply').writeAsStringSync(
          jsonEncode({
            'type': 'result',
            'result': jsonEncode({
              'summary': 'Official documentation',
              'values': {'ctx-size': 8192},
              'sources': ['https://example.com/docs'],
            }),
          }),
        );
        if (Platform.isWindows) {
          await buildProviderHelper(home, 'claude');
        } else {
          final helper = File('${home.path}/claude')
            ..writeAsStringSync(r'''#!/bin/sh
cat > "$HOME/prompt"
printf '%s\n' "$@" > "$HOME/args"
cat "$HOME/reply"
''');
          Process.runSync('chmod', ['+x', helper.path]);
        }
        final adapter = builtinAdapters().firstWhere(
          (a) => a.command == 'claude',
        );
        final run = smartLookup(
          {'command': 'claude'},
          adapter,
          {
            'HOME': home.path,
            'PATH': Platform.isWindows
                ? home.path
                : '${home.path}:/usr/bin:/bin',
            if (Platform.isWindows)
              for (final entry in Platform.environment.entries)
                if (entry.key.toUpperCase() == 'SYSTEMROOT')
                  'SystemRoot': entry.value,
          },
          home.path,
          'test',
          responseSchema: configProposalSchema(configFixture()),
          makePrompt: (p) => p,
        )!;
        final reply = await run(
          configPrompt(configFixture(), 'model', 'balanced', 'help', web: true),
        );
        expect(reply, contains('Official documentation'));
        expect(
          Directory(
            '${home.path}/.cache/maprisma/research',
          ).listSync().where((f) => f.path.endsWith('.json')),
          isEmpty,
        );
        expect(
          File('${home.path}/args').readAsStringSync(),
          contains('WebSearch'),
        );
        expect(
          File('${home.path}/prompt').readAsStringSync(),
          contains('Search official provider'),
        );
      },
    );
  });
}
