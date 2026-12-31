import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/draft_validation.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:maprisma_core/src/strata_probe.dart';
import 'package:test/test.dart';

void main() {
  test('only an exact local model and compare request with one window', () {
    const base = {
      'key': 'strata',
      'model': 'coder-iq1_m',
      'compare': true,
      'values': {'context': 65536},
    };
    expect(validDraftRequest(base), Platform.isLinux);
    for (final extra in [
      {'compare': false},
      {'model': '*'},
      {'model': '../local'},
      {'model': 'test/v2'},
      {
        'values': {'context': '65536'},
      },
      {
        'values': {'context': 2048},
      },
      {
        'values': {'context': 65536, 'port': 12000},
      },
      {
        'values': {'context': 65536, 'parallel': 1},
      },
      {'_revision': 'seen'},
    ]) {
      expect(validDraftRequest({...base, ...extra}), isFalse);
    }
  });

  test('memory and thermal checks cover startup and a loaded GPU', () {
    const gib = 1 << 30;
    final readings = {
      'cpu_c': 63,
      'gpu_c': 46,
      'hotspot_c': 65,
      'vram_c': 58,
      'vram_total': 24 * gib,
      'vram_used': 2 * gib,
      'gpu_busy_percent': 6,
    };
    String? guard(Map overrides, {int ram = 53, bool starting = true}) =>
        strataGuard(
          {...readings, ...overrides},
          ram * gib,
          55 * gib,
          starting: starting,
        );
    expect(guard({}), isNull);
    expect(guard({}, ram: 35), 'capacity');
    expect(guard({'gpu_busy_percent': 80}), 'capacity');
    expect(
      guard(
        {'gpu_busy_percent': 100, 'vram_used': 23 * gib},
        ram: 20,
        starting: false,
      ),
      isNull,
    );
    expect(guard({}, ram: 4, starting: false), 'capacity');
    expect(guard({'vram_used': 24 * gib}, starting: false), 'capacity');
    expect(guard({'hotspot_c': 89}, starting: false), 'thermal');
    expect(guard({'cpu_c': 81}, starting: false), 'thermal');
    expect(guard({'vram_c': null}, starting: false), 'sensors');
  });
  if (!Platform.isLinux) return;
  group('local HIP installation', () {
    late Directory home;
    late ScanFiles files;
    late File config, shard, engine;
    late List<String> args;
    late Map<String, dynamic> source;
    const model = 'coder-iq1_m';
    StrataProbe? probe() => StrataProbe.find(files, model);
    void save() => config.writeAsStringSync(jsonEncode(source));
    setUp(() {
      home = Directory.systemTemp.createTempSync('strata-comparison-');
      files = ScanFiles(AppIdentity(environment: {'HOME': home.path}));
      final data = '${home.path}/.local/share/strata';
      final release = '$data/terminal/1.0';
      final base = '${home.path}/model data';
      File write(String path) => File(path)
        ..createSync(recursive: true)
        ..writeAsStringSync('data');
      write('$release/bin/strata');
      Link('$data/terminal/current').createSync('1.0');
      engine = write('$data/components/engine/1.2-hip/strata');
      write('$data/components/engine/1.2-hip/engine-component.json');
      final expert = write('$release/data/expert-profile-coder.bin');
      final pack = '$base/packs/$model';
      write('$pack/dense.bin');
      write('$pack/tokenizer/tokenizer.json');
      write('$base/mtp/rt/experts.bin');
      shard = write('$base/models/test/model-00001-of-00002.gguf');
      final other = write('$base/models/test/model-00002-of-00002.gguf');
      args = [
        '--pack',
        pack,
        '--native',
        shard.path,
        '--ple-gguf',
        other.path,
        '--expert-profile',
        expert.path,
        '--expert-cache',
        'auto',
        '--prefill',
        'auto',
        '--spec',
        '4',
        '--spec-min-p',
        '0.5',
        '--mtp',
        '$base/mtp/rt',
        '--max-context',
        '131072',
        '--kv',
        'int8',
        '--kv-resident',
        '32768',
        '--vision',
        '--vram-reserve-mib',
        '700',
      ];
      source = {
        'exe': 'component:strata-engine',
        'args': args,
        'backend': 'hip',
        'gpu': 0,
        'lib_dirs': [],
        'model_name': 'coder-test',
        'cwd': release,
        'tokenizer': '$pack/tokenizer',
        'vision': {'exe': 'private-helper'},
        'log': 'unused',
      };
      config = write('$data/install/strata-$model.json');
      save();
    });
    tearDown(() => home.deleteSync(recursive: true));
    test('text-only copies keep the original untouched and limit choices', () {
      final s = probe()!;
      expect(s.context, 131072);
      expect(s.targets, [32768, 65536]);
      expect(s.weightBytes, 8);
      final draft = s.settings(65536);
      expect(draft['args'], containsAll(['65536', '3072']));
      expect(draft['args'], isNot(contains('--vision')));
      expect(draft.containsKey('vision'), isFalse);
      expect(s.mounts, isNot(contains('--bind')));
      expect(jsonEncode(draft), isNot(contains(home.path)));
      expect(s.settings(s.context)['args'], contains('131072'));
      expect(() => s.settings(8192), throwsFormatException);
      expect(config.readAsStringSync(), jsonEncode(source));
      args[args.indexOf('--kv-resident') + 1] = '65536';
      args[args.indexOf('--vram-reserve-mib') + 1] = '4096';
      save();
      expect(probe()!.targets, [65536]);
      expect(probe()!.settings(65536)['args'], contains('4096'));
    });
    test('revision changes for a replaced shard or engine', () {
      final initial = probe()!.revision;
      expect(probe()!.revision, initial);
      shard.writeAsStringSync('different weights');
      final next = probe()!.revision;
      expect(next, isNot(initial));
      engine.writeAsStringSync('new engine');
      expect(probe()!.revision, isNot(next));
    });
    test(
      'rejects custom commands, ambiguous flags, paths and stale manifests',
      () {
        source['exe'] = 'custom';
        save();
        expect(probe(), isNull);
        source['exe'] = 'component:strata-engine';
        for (final extra in [
          ['--pack', '/other'],
          ['--output', '/tmp'],
          ['--parallel', '2'],
        ]) {
          source['args'] = [...args, ...extra];
          save();
          expect(probe(), isNull);
        }
        source['args'] = args;
        save();
        shard.deleteSync();
        expect(probe(), isNull);
        Link(shard.path).createSync(engine.path);
        expect(probe(), isNull);
      },
    );
  });
}
