import 'dart:io';
import 'package:maprisma_core/src/action_rules.dart';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/core.dart';
import 'package:maprisma_core/src/core_tasks.dart';
import 'package:maprisma_core/src/draft_validation.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/provider_config.dart';
import 'package:maprisma_core/src/provider_config_files.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:test/test.dart';
import 'support/provider_config_fixture.dart';

void main() {
  const operation = 'models.validate_draft';
  const values = {'ctx-size': 8192, 'parallel': 1};
  const params = {'key': 'llamacpp', 'model': 'model', 'values': values};
  const sensors = {
    'gpu_busy_percent': 4,
    'vram_total': 24 << 30,
    'vram_used': 2 << 30,
  };

  test(
    'only Linux accepts a named local draft, with start and provider rules',
    () {
      expect(validDraftRequest(params), Platform.isLinux);
      for (final extra in [
        {'model': '*'},
        {'model': '../model'},
        {'model': '/etc/something'},
        {'model': 'x\n[y]'},
        {'model': ''},
        {'key': 'ollama'},
        {'address': 'https://example.invalid'},
        {'values': {}},
        {'_revision': 'fake'},
      ]) {
        expect(validDraftRequest({...params, ...extra}), isFalse);
      }
      expect(
        actionChecks(
          operation,
          Map.of(params),
        ).map((c) => (c.action, c.category, c.item)),
        [('start', 'models', 'model'), ('update', 'providers', 'llamacpp')],
      );
    },
  );

  test(
    'ambiguous and integrated GPU memory cannot stand in for the monitored device',
    () {
      const a = 'Vulkan0: Radeon (24576 MiB, 23000 MiB free)';
      const b = 'Vulkan1: integrated (32000 MiB, 30000 MiB free)';
      expect(draftDevice('$a\n$b', 24 << 30), 'Vulkan0');
      expect(draftDevice('$a\n$a', 24 << 30), isNull);
      expect(draftDevice(b, 24 << 30), isNull);
      expect(
        draftDevice('--host: GPU (24576 MiB, 20000 MiB free)', 24 << 30),
        isNull,
      );
    },
  );
  test('a second copy needs free memory alongside the existing provider', () {
    final math = ConfigMath(configFixture(), 'model');
    expect(draftFits(math, values, sensors), isTrue);
    for (final changed in [
      {'vram_used': 22 << 30},
      {'vram_total': 48 << 30},
      {'gpu_busy_percent': 85},
    ]) {
      expect(draftFits(math, values, {...sensors, ...changed}), isFalse);
    }
    expect(draftFits(math, values, {}), isFalse);
    expect(
      draftFits(
        ConfigMath(configFixture(weights: 0), 'model'),
        values,
        sensors,
      ),
      isFalse,
    );
  });
  if (!Platform.isLinux) return;
  late Directory home;
  late ProviderConfigFiles store;
  late RuntimeRecord rt;
  late File ini, gguf;
  setUp(() {
    home = Directory.systemTemp.createTempSync('draft-test-');
    final files = ScanFiles(
      AppIdentity(environment: {'HOME': home.path, 'PATH': ''}),
    );
    store = ProviderConfigFiles(files, ConfigFiles(Posix(), home.path));
    rt = RuntimeRecord('llamacpp', 'fixture')
      ..installed = true
      ..modelsDir = home.path
      ..models = ['model'];
    gguf = File('${home.path}/model.gguf')
      ..writeAsBytesSync(configGguf(131072));
    ini = File(store.context.modelsIni)
      ..createSync(recursive: true)
      ..writeAsStringSync(
        '[*]\nparallel = 1\ncache-type-k = f16\n[model]\nctx-size = 4096\ncache-type-k = q8_0\n',
      );
  });
  tearDown(() => home.deleteSync(recursive: true));

  test(
    'test uses preview output and inherits removed overrides without writing',
    () {
      final before = ini.readAsStringSync();
      const edits = {'ctx-size': 8192, 'cache-type-k': null, 'threads': 4};
      final proposed = store.changes(rt, 'model', edits).single.next;
      final options = draftOptions(
        store,
        configFixture(),
        'model',
        gguf.path,
        proposed,
        edits,
      );
      expect(options.context, 8192);
      expect(options.args, [
        '--model',
        gguf.path,
        '--cache-type-k',
        'f16',
        '--threads',
        '4',
      ]);
      expect(ini.readAsStringSync(), before);
    },
  );
  test('reject a stale or ambiguous INI and never forward extra options', () {
    for (final text in [
      'ctx-size = 4096\nparallel = 1',
      'ctx-size = 8192\nparallel = 2',
      'ctx-size = 8192\nparallel = 1\nhost = 0.0.0.0',
      'ctx-size = 8192\nparallel = 1\nmodel = ${ini.path}',
      'ctx-size = 8192\nparallel = 1\nthreads = --port',
      'ctx-size = 8192',
    ]) {
      expect(
        () => draftOptions(
          store,
          configFixture(),
          'model',
          gguf.path,
          '[model]\n$text\n',
          values,
        ),
        throwsFormatException,
      );
    }
  });
  test(
    'quoted paths match discovery, missing preset files refuse before launch',
    () {
      final alias = gguf.renameSync('${home.path}/My Model.gguf');
      const preset = '[model]\nctx-size = 8192\nparallel = 1\n';
      final quoted = '${preset}model = "${alias.path}"\n';
      ini.writeAsStringSync(quoted);
      final file = store.context.llamaModelFile('', 'model')!;
      expect(file, alias.path);
      expect(
        draftOptions(
          store,
          configFixture(),
          'model',
          file,
          quoted,
          values,
        ).args,
        contains(alias.path),
      );
      expect(
        () => draftOptions(
          store,
          configFixture(),
          'model',
          file,
          '${preset}model = ${home.path}/gone.gguf\n',
          values,
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'reason',
            'unsupported',
          ),
        ),
      );
    },
  );

  test('revision binds the file, preset and build but not free VRAM', () {
    final facts = configFixture();
    String key() => draftRevision(store, rt, facts, 'model');
    final first = key();
    facts['hardware']['vram_available'] = 0;
    expect(key(), first);
    ini.writeAsStringSync('# edited\n', mode: FileMode.append);
    final second = key();
    expect(second, isNot(first));
    gguf.writeAsStringSync('updated');
    final third = key();
    expect(third, isNot(second));
    facts['build_mark'] = 'changed';
    expect(key(), isNot(third));
  });
  test('missing facts, invalid values and raw paths launch no worker', () {
    final service = CoreService(
      environment: {
        'HOME': home.path,
        'PATH': '',
        'MAPRISMA_DESKTOP': 'generic',
      },
      migrate: false,
      projectSchedules: false,
    );
    addTearDown(service.dispose);
    expect(service.configRoute(operation, Map.of(params)), {'error': 'stale'});
    service.configCache.keep('llamacpp', configFixture());
    for (final edits in [
      {'model': gguf.path},
      {'ctx-size': -1},
      {'host': 'localhost'},
    ]) {
      expect(
        () => service.configRoute(operation, {...params, 'values': edits}),
        throwsFormatException,
      );
    }
    expect(service.tasks.items, isEmpty);
  });
  test(
    'stop when a sensor disappears, retain measurement lock until exit',
    () async {
      var visible = true;
      final tasks = CoreTasks(
        ['/bin/sh', '-c', 'cat >/dev/null;exec sleep 20'],
        sample: () =>
            (hot: false, readings: {'cpu_c': 54, if (visible) 'hotspot_c': 52}),
      );
      final id = tasks.start(operation, Map.of(params))['task'] as String;
      addTearDown(() => tasks.cancel(id));
      final other =
          tasks.start('models.measure', Map.of(params))['task'] as String;
      expect(tasks.status(other)['result']['refused'], contains('Another'));
      visible = false;
      await tasks.items[id]!.completion!.timeout(const Duration(seconds: 6));
      expect(tasks.status(id)['result']['refused'], 'sensors');
      expect(tasks.monitor('llamacpp')['state'], 'refused');
      final refused = tasks.start(operation, Map.of(params))['task'] as String;
      expect(tasks.status(refused)['result']['refused'], 'sensors');
      expect(tasks.items[refused]!.process, isNull);
    },
  );
  test('draft report includes only temperatures from its own run', () async {
    var temp = 64;
    final tasks = CoreTasks(
      [
        '/bin/sh',
        '-c',
        r'''cat >/dev/null
echo '{"type":"result","result":{"rounds":3}}'
''',
      ],
      sample: () => (
        hot: false,
        readings: {'cpu_c': temp, 'hotspot_c': 52, 'gpu_busy_percent': 85},
      ),
    );
    for (final reading in [64, 46]) {
      temp = reading;
      final id = tasks.start(operation, Map.of(params))['task'] as String;
      await tasks.items[id]!.completion;
      expect(tasks.status(id)['result']['peaks'], {
        'cpu_c': reading,
        'hotspot_c': 52,
      });
    }
  });
  test('thermal preflight never starts a draft worker', () {
    final tasks = CoreTasks([], tooHot: () => true);
    final id = tasks.start(operation, Map.of(params))['task'] as String;
    expect(tasks.status(id)['result']['refused'], contains('Temperature'));
    expect(tasks.monitor('llamacpp')['state'], 'thermal');
  });
}
