import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/context.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/llm_tuning.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'model_choice_test.dart' show llamaSetup;
import 'support/private_fixture.dart';
import 'support/provider_config_fixture.dart' show configGguf;

/// Task 029: a context the app works out for a llama.cpp model (connecting
/// it to an agent) counts only the model's own section, and brings a q8_0
/// KV cache and flash attention where nothing is set (context_ctl alike).
void main() {
  late Directory home;
  late ContextReader reader;
  setUp(() {
    home = Directory.systemTemp.createTempSync('llama-sizing-');
    Directory('${home.path}/.config/llama.cpp').createSync(recursive: true);
    reader = ContextReader(
      ScanFiles(AppIdentity(environment: {'HOME': home.path})),
      ConfigFiles(Posix(), home.path),
    );
  });
  tearDown(() => home.deleteSync(recursive: true));
  void ini(String text) => File(reader.modelsIni).writeAsStringSync(text);

  test('the catch-all context is not the model\'s own', () {
    ini('version = 1\n\n[*]\nctx-size = 8192\n\n[Set]\nctx-size = 32768\n');
    expect(reader.llamaOwnContext('Qwen'), 0);
    expect(reader.llamaOwnContext('Set'), 32768);
    // The readers that show what a model runs with still count "[*]".
    expect(reader.llamaSettings('Qwen').$1, 8192);
  });

  test('standalone preset carries its own window to Hermes and OpenClaw', () {
    const name = 'Qwen3.5-0.8B-Q8_0';
    final (:home, :core) = llamaSetup(name);
    addTearDown(core.dispose);
    final reader = core.llm.contexts!;
    final gguf = File(p.join(home.path, 'test.gguf'))
      ..writeAsBytesSync(configGguf(262144));
    final preset = writePrivateFixture(
      reader.modelsIni,
      '[$name]\nmodel = "${gguf.path}"\nctx-size = 65536\nparallel = 1\n',
    );
    final before = preset.readAsStringSync();
    final rt = ProviderScans(
      core.reads.files,
    ).scan().singleWhere((r) => r.key == 'llamacpp');
    expect(rt.modelsDir, isEmpty);
    expect(rt.models, contains(name));
    expect(reader.llamaModelFile('', name), gguf.path);
    final hermes = core.llm.plan('hermes', rt, name, true);
    expect(
      hermes.changes.single.next,
      contains('$name:\n        context_length: 65536'),
    );
    final claw = core.llm.plan('openclaw', rt, name, true);
    final data = jsonDecode(claw.changes.single.next);
    final models = data['models']['providers']['llama-local']['models'] as List;
    expect(
      models.singleWhere((row) => row['id'] == name)['contextWindow'],
      65536,
    );
    expect(hermes.contexts, isEmpty);
    expect(claw.contexts, isEmpty);
    expect(preset.readAsStringSync(), before);
  });

  test(
    'standalone preset cannot borrow a path, wildcard window or stale model',
    () {
      final path = File(p.join(home.path, 'real.gguf'))
        ..writeAsBytesSync(configGguf(32768));
      final rt = RuntimeRecord('llamacpp', 'llama.cpp')
        ..models = ['alias']
        ..modelFiles = [path.path];
      const head = '[*]\nctx-size=16384\nparallel=2\n[alias]\n';
      final own = 'model=${path.path}\nctx-size=131072\n';
      ini('$head$own');
      expect(reader.connectExtra(rt, 'alias').$1, {'alias': 32768});
      ini('$head${own}parallel=8\n');
      expect(reader.connectExtra(rt, 'alias').$1, {'alias': 16384});
      expect(reader.connectExtra(rt, 'ali').$1, isEmpty);
      for (final section in [
        'model=${path.path}\n',
        'ctx-size=65536\n[other]\nmodel=${path.path}\n',
        'model=real.gguf\nctx-size=65536\n',
        '$own$own',
        '${own}parallel=0\n',
        '$own[alias]\nctx-size=8192\n',
      ]) {
        ini('$head$section');
        expect(reader.connectExtra(rt, 'alias').$1, isEmpty);
      }
      ini('$head$own');
      rt.modelFiles.clear();
      expect(reader.connectExtra(rt, 'alias').$1, isEmpty);
      rt.modelFiles.add(path.path);
      path.writeAsStringSync('invalid');
      expect(reader.connectExtra(rt, 'alias').$1, isEmpty);
      path.deleteSync();
      expect(reader.connectExtra(rt, 'alias').$1, isEmpty);
    },
  );

  test('sized for the cache set, else q8_0', () {
    ini('[*]\nctx-size = 8192\n');
    expect(reader.llamaAutoCache('Qwen'), 'q8_0');
    ini('[*]\ncache-type-k = q4_0\n');
    expect(reader.llamaAutoCache('Qwen'), 'q4_0');
    ini('[*]\ncache-type-k = q4_0\n\n[Qwen]\ncache-type-k = f16\n');
    expect(reader.llamaAutoCache('Qwen'), 'f16');
  });

  test('q8_0 and flash attention only where nothing is set', () {
    final fresh = ContextReader.llamaSizedText(
      'version = 1\n\n[*]\nctx-size = 8192\n',
      'Qwen',
      65536,
    );
    final section = fresh.split('[Qwen]')[1];
    for (final line in [
      'ctx-size = 65536',
      'cache-type-k = q8_0',
      'cache-type-v = q8_0',
      'flash-attn = on',
    ]) {
      expect(section, contains(line));
    }
    expect(fresh, contains('[*]\nctx-size = 8192'));
    final chosen = ContextReader.llamaSizedText(
      '[*]\ncache-type-k = q4_0\ncache-type-v = q4_0\nflash-attn = off\n',
      'Qwen',
      65536,
    );
    expect(chosen.split('[Qwen]')[1].trim(), 'ctx-size = 65536');
  });

  test(
    'Set to … brings q8_0 and flash attention like a worked-out context',
    () {
      ini('version = 1\n\n[*]\nctx-size = 8192\n');
      final change = LlmTuning(
        reader,
        home.path,
      ).contextChanges('llamacpp', 'Qwen', 65536).single;
      final section = change.next.split('[Qwen]')[1];
      for (final line in [
        'ctx-size = 65536',
        'cache-type-k = q8_0',
        'cache-type-v = q8_0',
        'flash-attn = on',
      ]) {
        expect(section, contains(line));
      }
    },
  );
}
