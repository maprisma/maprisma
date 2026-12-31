import 'dart:convert';
import 'dart:io';
import 'support/test_link.dart';
import 'dart:typed_data';
import 'package:maprisma_core/src/context.dart';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:maprisma_core/src/llama_tune.dart';
import 'package:maprisma_core/src/llama_probe.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

const gib = 1024 * 1024 * 1024;

/// A GGUF header (no tensors): a llama model with a KV cache.
List<int> gguf(int trained) {
  final out = BytesBuilder();
  void u32(int v) => out.add(
    (ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List(),
  );
  void u64(int v) => out.add(
    (ByteData(8)..setUint64(0, v, Endian.little)).buffer.asUint8List(),
  );
  void str(String s) {
    u64(utf8.encode(s).length);
    out.add(utf8.encode(s));
  }

  final ints = {
    'llama.context_length': trained,
    'llama.block_count': 32,
    'llama.attention.head_count': 32,
    'llama.attention.head_count_kv': 8,
    'llama.embedding_length': 4096,
  };
  out.add(ascii.encode('GGUF'));
  u32(3);
  u64(0);
  u64(1 + ints.length);
  str('general.architecture');
  u32(8);
  str('llama');
  for (final e in ints.entries) {
    str(e.key);
    u32(4);
    u32(e.value);
  }
  return out.toBytes();
}

/// Task 029: llama_tune measures with the build the service runs.
void main() {
  late Directory root;
  late String binary, used, execPath;
  late List<(List<String>, Map<String, String>)> runs;
  String? routerAnswer, ollamaAnswer;
  var mainPid = 0;
  var memoryRunFails = false;
  var failBatch = '';

  setUp(() {
    root = Directory(
      Directory.systemTemp
          .createTempSync(Platform.isWindows ? 'llama tune-' : 'llama-tune-')
          .resolveSymbolicLinksSync(),
    );
    Directory('${root.path}/llama').createSync();
    binary = p.join(root.path, 'llama', 'llama-server');
    File(binary).writeAsStringSync('');
    File('${root.path}/llama/llama-bench').writeAsStringSync('');
    if (Platform.isLinux) {
      Process.runSync('/usr/bin/chmod', [
        '700',
        binary,
        '${root.path}/llama/llama-bench',
      ]);
    }
    File('${root.path}/server.env').writeAsStringSync(
      '# comment\nLLAMA_ARG_PORT=8080\nGGML_VK_VISIBLE_DEVICES=0\n',
    );
    for (final (card, total) in [('card0', 512 << 20), ('card1', 24 * gib)]) {
      Directory('${root.path}/drm/$card/device').createSync(recursive: true);
      File(
        '${root.path}/drm/$card/device/mem_info_vram_total',
      ).writeAsStringSync('$total\n');
      File(
        '${root.path}/drm/$card/device/mem_info_vram_used',
      ).writeAsStringSync('${1 * gib}\n');
    }
    used = '${root.path}/drm/card1/device/mem_info_vram_used';
    Directory('${root.path}/models').createSync();
    File('${root.path}/models/Big.gguf').writeAsBytesSync(gguf(1048576));
    runs = [];
    routerAnswer = null;
    ollamaAnswer = null;
    mainPid = 0;
    memoryRunFails = false;
    failBatch = '';
    execPath = binary;
  });
  tearDown(() => root.deleteSync(recursive: true));

  LlamaTuner tuner({ServerProbe probe = probeLlamaServer}) => LlamaTuner(
    probe: probe,
    home: root.path,
    environment: {'PATH': '/usr/bin:/bin', 'HOME': root.path},
    sysfs: '${root.path}/drm',
    proc: '${root.path}/proc',
    sample: const Duration(milliseconds: 5),
    fetch: (url) async => url.endsWith('/models')
        ? routerAnswer
        : (url.endsWith('/api/ps') ? ollamaAnswer : null),
    run: (argv, env, timeout) async {
      runs.add((argv, env));
      if (argv.contains('show')) {
        return (
          'ExecStart={ path=$execPath ; argv[]=$execPath --models-preset x ; ignore_errors=no }\n'
              'Environment=LD_LIBRARY_PATH=/opt/rocm/lib\n'
              'EnvironmentFiles=${root.path}/server.env (ignore_errors=no)\n'
              'MainPID=$mainPid\n',
          true,
        );
      }
      if (argv.contains('--list-devices')) {
        return (
          'Available devices:\n  Vulkan0: AMD Radeon RX 7900 XTX (24560 MiB, 23372 MiB free)\n',
          true,
        );
      }
      if (argv.contains('--version')) return ('version: 12078 (abc)\n', true);
      final ub = argv[argv.indexOf('-ub') + 1];
      if (ub == failBatch) return ('', false);
      if (argv[argv.indexOf('-n') + 1] == '$tuneGen') {
        // 2048 is faster than 1024, but by less than 3 %: 1024 stays.
        const pp = {512: 8000.0, 1024: 8500.0, 2048: 8700.0};
        return (
          jsonEncode([
            for (final e in pp.entries) ...[
              {
                'n_ubatch': e.key,
                'n_prompt': 2048,
                'n_gen': 0,
                'avg_ts': e.value,
              },
              {'n_ubatch': e.key, 'n_prompt': 0, 'n_gen': 64, 'avg_ts': 235.0},
            ],
          ]),
          true,
        );
      }
      // The memory run: the card holds 6 GiB more while it runs.
      File(used).writeAsStringSync('${7 * gib}\n');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      File(used).writeAsStringSync('${1 * gib}\n');
      return ('[]', !memoryRunFails);
    },
  );

  test(
    'guided tuning selects a measured batch and bounds context for one request',
    () async {
      for (final (goal, batch) in [
        ('fast', 512),
        ('balanced', 1024),
        ('sustained', 512),
        ('long_context', 1024),
      ]) {
        final result = await tuner().measure(
          ['Big'],
          '${root.path}/models',
          '127.0.0.1:8080',
          '',
          (folder, name) => '$folder/$name.gguf',
          goal: goal,
        );
        final model = (result['models'] as List).single as Map<String, dynamic>;
        expect(model['ctx'], greaterThan(65536));
        expect(wouldShrinkContext('[*]\nctx-size = 1048576\n', model), isTrue);
        expect(wouldShrinkContext('[*]\nctx-size = 8192\n', model), isFalse);
        expect(model['ubatch'], batch);
        expect(
          tunedIniText('[*]\nparallel = 4\n', model),
          contains('parallel = 1'),
        );
      }
      File('${root.path}/models/Big.gguf').writeAsBytesSync(gguf(8192));
      final result = await tuner().measure(
        ['Big'],
        '${root.path}/models',
        '127.0.0.1:8080',
        '',
        (folder, name) => '$folder/$name.gguf',
        goal: 'sustained',
      );
      expect((result['models'] as List).single['ctx'], 8192);
    },
  );
  test('the build the service runs, with its environment', () async {
    final built = (await tuner().build())!;
    expect(built.binary, binary);
    expect(built.kind, 'vulkan');
    expect(built.version, 'b12078');
    expect(built.environment['LD_LIBRARY_PATH'], '/opt/rocm/lib');
    expect(built.environment['GGML_VK_VISIBLE_DEVICES'], '0');
    expect(built.mark, 'vulkan ${p.dirname(binary)} b12078');
    expect(built.script, isFalse);
  });

  test('a link in ExecStart: llama-bench next to the real binary', () async {
    Directory('${root.path}/bin').createSync();
    execPath = '${root.path}/bin/llama-server';
    if (!fixtureSymlink(execPath, binary)) return;
    final built = (await tuner().build())!;
    expect(built.binary, binary);
    expect(built.script, isFalse);
  });

  test(
    'a wrapper script: the running service\'s program and environment',
    () async {
      Directory('${root.path}/bin').createSync();
      execPath = '${root.path}/bin/llama-server';
      File(execPath).writeAsStringSync(
        '#!/usr/bin/env bash\nexport LD_LIBRARY_PATH=/rocm/lib\nexec $binary "\$@"\n',
      );
      if (Platform.isLinux) {
        Process.runSync('/usr/bin/chmod', ['700', execPath]);
      }
      // Stopped: the script is all there is; its build is not known.
      var built = (await tuner().build())!;
      expect(built.script, isTrue);
      await expectLater(
        tuner().measure(
          ['Big'],
          '${root.path}/models',
          '127.0.0.1:8080',
          '',
          (folder, name) => '$folder/$name.gguf',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('started by a script'),
          ),
        ),
      );
      // Running: the script exec'd the real binary, with its exports.
      mainPid = 4242;
      Directory('${root.path}/proc/4242').createSync(recursive: true);
      if (!fixtureSymlink('${root.path}/proc/4242/exe', binary)) return;
      File('${root.path}/proc/4242/environ').writeAsStringSync(
        'PATH=/usr/bin\x00LD_LIBRARY_PATH=/rocm/lib\x00ROCM_PATH=/rocm\x00',
      );
      built = (await tuner().build())!;
      expect(built.binary, binary);
      expect(built.script, isFalse);
      expect(built.environment['ROCM_PATH'], '/rocm');
      expect(built.environment['LD_LIBRARY_PATH'], '/rocm/lib');
      expect(built.devices, contains('Vulkan0: AMD Radeon RX 7900 XTX'));
      final version = runs.lastWhere((r) => r.$1.contains('--version'));
      expect(version.$1.first, binary);
      expect(version.$2['ROCM_PATH'], '/rocm');
    },
  );

  test(
    'the fastest batch size, the context from the measured memory',
    () async {
      final result = await tuner().measure(
        ['Big'],
        '${root.path}/models',
        '127.0.0.1:8080',
        '[*]\nctx-size = 8192\n',
        (folder, name) => '$folder/$name.gguf',
      );
      expect(result['build'], 'vulkan');
      expect(result['skipped'], isEmpty);
      final m = (result['models'] as List).single as Map;
      expect(m['ubatch'], 1024);
      expect(m['pp'], 8500);
      expect(m['tg'], 235);
      expect(m['used'], 6 * gib);
      final (perToken, _) = kvLayout(
        readGguf('${root.path}/models/Big.gguf'),
        'q8_0',
      );
      final room = 24 * gib - 1 * gib - tuneMargin - 6 * gib;
      expect(m['ctx'], (room ~/ perToken + 2064) ~/ 4096 * 4096);
      final weights = sizeOf('${root.path}/models/Big.gguf');
      final (_, fixed) = kvLayout(
        readGguf('${root.path}/models/Big.gguf'),
        'q8_0',
      );
      expect(
        m['reserve'],
        (6 * gib - weights - fixed - (tunePrompt + tuneMemGen) * perToken)
                .clamp(0, 6 * gib) +
            tuneMargin,
      );
      expect(m['cache_k'], 'q8_0');
      expect(m['cache_v'], 'q8_0');
      // The bench ran the service's build with its environment, q8_0 and
      // flash attention (nothing set in models.ini).
      final bench = runs.firstWhere((r) => r.$1.first.endsWith('llama-bench'));
      expect(bench.$1, containsAllInOrder(['-fa', '1', '-ctk', 'q8_0']));
      expect(bench.$2['LD_LIBRARY_PATH'], '/opt/rocm/lib');
    },
  );

  test(
    'split, CPU tensors and MTP use the service binary and keep the last proven context',
    () async {
      final extra = File('${root.path}/engram weights.gguf_file')
        ..writeAsStringSync('second');
      final ini =
          '[*]\nctx-size = 8192\nthreads = 16\n[Big]\nple = ${extra.path}\noverride-tensor = per_layer_token_embd=CPU\nspec-type = draft-mtp\nspec-draft-n-max = 2\nctx-size = 98304\nparallel = 1\nhost = 0.0.0.0\n';
      final windows = <int>[];
      late List<String> options;
      File('${root.path}/llama/llama-bench').deleteSync();
      final t = tuner(
        probe: (exe, env, args, ctx, {pressure}) async {
          options = args;
          windows.add(ctx);
          File(
            used,
          ).writeAsStringSync('${(windows.length == 1 ? 20 : 24) * gib}');
          await Future<void>.delayed(const Duration(milliseconds: 35));
          File(used).writeAsStringSync('$gib');
          return (pp: 2000, tg: 170);
        },
      );
      final result = await t.measure(
        ['Big'],
        '${root.path}/models',
        'localhost',
        ini,
        (f, n) => '$f/$n.gguf',
        goal: 'balanced',
      );
      expect(windows.first, 98304);
      expect(windows.last, greaterThan(98304));
      expect(
        options,
        containsAllInOrder([
          '--ple',
          extra.path,
          '--override-tensor',
          'per_layer_token_embd=CPU',
          '--threads',
          '16',
          '--spec-type',
          'draft-mtp',
          '--spec-draft-n-max',
          '2',
        ]),
      );
      expect(options, isNot(contains('0.0.0.0')));
      final row = (result['models'] as List).single as Map<String, dynamic>;
      expect(row['ctx'], 98304);
      expect(row['used'], 19 * gib);
      expect(row['tg'], 170);
      final next = tunedIniText(ini, row);
      expect(next, contains('ple = ${extra.path}'));
      expect(next, contains('spec-type = draft-mtp'));
      final saved = withMeasurement({}, result, DateTime.utc(2026));
      expect(saved['models']['Big']['probe'], row['probe']);
      expect(saved['models']['Big']['vram'], 24 * gib);
      final file = '${root.path}/models/Big.gguf';
      final key = probeKey(file, ContextReader.llamaEffective(next, 'Big'), '');
      final initial = {
        'cache-type-k': 'q4_0',
        'batch-size': '16384',
        'flash-attn': '',
      };
      final written = {
        ...initial,
        'cache-type-v': 'q8_0',
        'batch-size': '8192',
        'flash-attn': 'on',
      };
      expect(probeSettings(initial).cacheV, 'q8_0');
      expect(probeKey(file, initial, ''), probeKey(file, written, ''));
      expect(
        probeKey(file, initial, ''),
        isNot(probeKey(file, {...written, 'cache-type-v': 'q4_0'}, '')),
      );
      expect(
        () => probeOptions({'gpu-layers': '--host'}),
        throwsFormatException,
      );
      extra.writeAsStringSync('replaced');
      expect(
        probeKey(file, ContextReader.llamaEffective(next, 'Big'), ''),
        isNot(key),
      );
    },
    skip: !Platform.isLinux,
  );

  test(
    'a failed or over-budget preset backs off and keeps both fingerprints',
    () async {
      const ini =
          '[Big]\nspec-type = draft-mtp\nctx-size = 98304\nubatch-size = 1024\n';
      final folder = '${root.path}/models';
      final reader = ContextReader(
        ScanFiles(AppIdentity(environment: {'HOME': root.path})),
        ConfigFiles(Posix(), root.path),
      );
      final config = File(reader.modelsIni)..createSync(recursive: true);
      for (final failed in [false, true]) {
        config.writeAsStringSync(ini);
        final trials = <(int, String)>[];
        final t = tuner(
          probe: (_, _, args, window, {pressure}) async {
            trials.add((window, args[args.indexOf('--ubatch-size') + 1]));
            expect(args[args.indexOf('--batch-size') + 1], '2048');
            if (failed && trials.length == 1) return null;
            File(used).writeAsStringSync(
              '${24 * gib - (trials.length == 1 ? 452 : 1099) * (1 << 20)}',
            );
            if (trials.length == 1) {
              await pressure!.timeout(const Duration(seconds: 1));
            } else {
              await Future<void>.delayed(const Duration(milliseconds: 35));
            }
            File(used).writeAsStringSync('$gib');
            return (pp: 123, tg: 161);
          },
        );
        final result = await t.measure(
          ['Big'],
          folder,
          'localhost',
          ini,
          reader.llamaModelFile,
          goal: 'long_context',
        );
        expect(trials, [(98304, '1024'), (90112, '512')]);
        final row = result['models'].single as Map<String, dynamic>;
        expect(row['ctx'], 90112);
        expect(row['ubatch'], 512);
        expect(row['reserve'], tuneMargin);
        expect(wouldShrinkContext(ini, row), isTrue);
        expect(config.readAsStringSync(), ini);
        final saved = withMeasurement({}, result, DateTime.utc(2026));
        final build = (await t.build())!;
        Map matching() =>
            matchingTuningRecord(saved, build, reader, folder, [
                  'Big',
                ], 24 * gib)['models']
                as Map;
        expect(matching()['Big']['ctx'], 90112);
        final next = tunedIniText(ini, row);
        config.writeAsStringSync(next);
        expect(matching()['Big']['ubatch'], 512);
        config.writeAsStringSync(next.replaceAll('512', '256'));
        expect(matching(), isEmpty);
      }
    },
    skip: !Platform.isLinux,
  );

  test(
    'fallback stops at the trial limit, minimum pair or newly busy GPU',
    () async {
      for (final mode in ['limit', 'floor', 'busy', 'no sample']) {
        final trials = <int>[];
        final t = tuner(
          probe: (_, _, _, window, {pressure}) async {
            trials.add(window);
            if (mode == 'busy') ollamaAnswer = '{"models":[{}]}';
            return mode == 'no sample' ? (pp: 1, tg: 1) : null;
          },
        );
        final result = await t.measure(
          ['Big'],
          '${root.path}/models',
          'localhost',
          '[Big]\nspec-type = draft-mtp\n${mode == 'floor' ? 'ubatch-size = 64' : 'ctx-size = 98304'}\n',
          (f, n) => '$f/$n.gguf',
        );
        ollamaAnswer = null;
        expect(trials, switch (mode) {
          'limit' => [98304, 90112, 65536],
          'floor' => [4096],
          _ => [98304],
        });
        expect(result['models'], isEmpty);
      }
    },
    skip: !Platform.isLinux,
  );

  test(
    'ordinary models retry an aborted speed sweep or memory winner',
    () async {
      for (final batch in ['512,1024,2048', '1024']) {
        failBatch = batch;
        final result = await tuner().measure(
          ['Big'],
          '${root.path}/models',
          'localhost',
          '',
          (f, n) => '$f/$n.gguf',
        );
        final row = result['models'].single as Map;
        expect(row['ubatch'], 512);
        expect(row['pp'], 8000);
        expect(row['used'], 6 * gib);
      }
    },
  );

  test('memory pressure reaps the private server before returning', () async {
    final marker = File(p.join(root.path, 'pid'));
    final stub = File(p.join(root.path, 'server.sh'))
      ..writeAsStringSync(r'''
echo $$ > "$1"
exec /bin/sleep 15
''');
    final result = await probeLlamaServer(
      '/bin/sh',
      Platform.environment,
      [stub.path, marker.path],
      4096,
      pressure: Future<void>.delayed(const Duration(milliseconds: 350)),
    ).timeout(const Duration(seconds: 3));
    expect(result, isNull);
    final pid = int.parse(marker.readAsStringSync().trim());
    expect(Directory('/proc/$pid').existsSync(), isFalse);
  }, skip: !Platform.isLinux);

  test(
    'stopping a probe removes its private server and socket directory',
    () async {
      final launcher = File(p.join(root.path, 'probe.dart'))
        ..writeAsStringSync('''
import 'dart:io';
import 'package:maprisma_core/src/llama_probe.dart';
Future<void> main(List<String> args) async {
  await probeLlamaServer('/bin/sh', Platform.environment, args, 4096);
}
''');
      final marker = File(p.join(root.path, 'pid'));
      final stub = File(p.join(root.path, 'server.sh'))
        ..writeAsStringSync(r'''
echo $$ > "$1"
exec /bin/sleep 15
''');
      final worker = await Process.start(
        Platform.resolvedExecutable,
        [
          '--packages=${p.absolute('.dart_tool', 'package_config.json')}',
          launcher.path,
          stub.path,
          marker.path,
        ],
        environment: {'TMPDIR': root.path},
      );
      addTearDown(() => worker.kill());
      for (
        var i = 0;
        i < 200 && (!marker.existsSync() || marker.lengthSync() == 0);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      final pid = int.parse(marker.readAsStringSync().trim());
      expect(worker.kill(), isTrue);
      expect(await worker.exitCode.timeout(const Duration(seconds: 3)), 143);
      expect(Directory('/proc/$pid').existsSync(), isFalse);
      expect(
        root.listSync().where(
          (e) => p.basename(e.path).startsWith('maprisma-tune-'),
        ),
        isEmpty,
      );
    },
    skip: !Platform.isLinux,
  );

  test(
    'unverified probes and missing companion files never yield a draft',
    () async {
      expect(needsServerProbe('a-00001-of-00002.gguf', {}), isTrue);
      final t = tuner(probe: (_, _, _, _, {pressure}) async => null);
      for (final setting in ['spec-type = draft-mtp', 'ple = missing.gguf']) {
        final result = await t.measure(
          ['Big'],
          '${root.path}/models',
          'localhost',
          '[Big]\n$setting\n',
          (f, n) => '$f/$n.gguf',
        );
        expect(result['models'], isEmpty);
        expect(result['skipped'], hasLength(1));
      }
    },
    skip: !Platform.isLinux,
  );

  test('refused while a model holds the card', () async {
    routerAnswer = '{"data":[{"id":"x","status":{"value":"loaded"}}]}';
    await expectLater(
      tuner().measure(
        ['Big'],
        '${root.path}/models',
        '127.0.0.1:8080',
        '',
        (folder, name) => '$folder/$name.gguf',
      ),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          'The card is in use: a model is loaded in llama.cpp. Measure again when it is idle.',
        ),
      ),
    );
    expect(runs.where((r) => r.$1.first.endsWith('llama-bench')), isEmpty);
  });

  test('something else on Ollama\'s port does not stop it', () async {
    ollamaAnswer = '<html>not ollama</html>';
    final result = await tuner().measure(
      ['Big'],
      '${root.path}/models',
      '127.0.0.1:8080',
      '',
      (folder, name) => '$folder/$name.gguf',
    );
    expect((result['models'] as List).single['name'], 'Big');
  });

  test('a memory run that does not finish: skipped, no context', () async {
    memoryRunFails = true;
    final result = await tuner().measure(
      ['Big'],
      '${root.path}/models',
      '127.0.0.1:8080',
      '',
      (folder, name) => '$folder/$name.gguf',
    );
    expect(result['models'], isEmpty);
    expect(
      (result['skipped'] as List).single['reason'],
      'llama-bench did not finish',
    );
  });

  test('the section written', () {
    final m = {'name': 'Big', 'ctx': 131072, 'ubatch': 1024, 'batch': 2048};
    final text = tunedIniText('[*]\nctx-size = 8192\n', m);
    final section = text.split('[Big]')[1];
    for (final line in [
      'ctx-size = 131072',
      'ubatch-size = 1024',
      'batch-size = 2048',
      'cache-type-k = q8_0',
      'flash-attn = on',
    ]) {
      expect(section, contains(line));
    }
  });

  test('the record: measured and skipped models count, per build', () {
    final at = DateTime.utc(2026, 11, 4);
    var record = withMeasurement(
      {'models': {}},
      {
        'mark': 'vulkan /x b12078',
        'build': 'vulkan',
        'build_path': '/x/llama-server',
        'version': 'b12078',
        'models': [
          {'name': 'Big', 'ctx': 131072, 'ubatch': 1024, 'pp': 8500, 'tg': 235},
        ],
        'skipped': [
          {'name': 'Whisper', 'reason': 'its memory per token is not known'},
        ],
      },
      at,
    );
    final big = (record['models'] as Map)['Big'] as Map;
    expect(big['ctx'], 131072);
    expect(big['date'], '2026-11-04T00:00:00.000Z');
    expect(
      untunedModels(record, ['Big', 'Whisper', 'New'], 'vulkan /x b12078'),
      ['New'],
    );
    // Another build: all of them again.
    expect(untunedModels(record, ['Big', 'Whisper'], 'rocm /y b12100'), [
      'Big',
      'Whisper',
    ]);
    // Written and read back.
    final path = '${root.path}/state/llm-tuning.json';
    Directory('${root.path}/state').createSync();
    File(path).writeAsStringSync(jsonEncode(record));
    record = readTuningRecord(path);
    expect(untunedModels(record, ['Big'], 'vulkan /x b12078'), isEmpty);
    expect(readTuningRecord('${root.path}/none.json'), {'models': {}});
  });
}
