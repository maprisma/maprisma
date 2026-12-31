import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'draft_workload.dart';
import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'connect_apply.dart';
import 'context.dart';
import 'llama_probe.dart';
import 'llama_tune.dart';
import 'ollama_probe.dart';
import 'posix_ffi.dart';
import 'provider_config.dart';
import 'provider_config_files.dart';
import 'provider_scans.dart';
import 'scan_files.dart';
import 'strata.dart';
import 'strata_probe.dart';
import 'tuning_temperature.dart';

part 'ollama_draft.dart';

bool validDraftRequest(Map params) {
  final model = params['model'], values = params['values'];
  return Platform.isLinux &&
      (params.length == 3 || params.length == 4 && params['compare'] is bool) &&
      model is String &&
      model.trim().isNotEmpty &&
      model != '*' &&
      model.length <= 255 &&
      (params['key'] == 'llamacpp' &&
              !RegExp(r'[\x00-\x1f/\\\[\]]|^\.{1,2}$').hasMatch(model) ||
          params['key'] == 'strata' &&
              params['compare'] == true &&
              StrataFacts.modelId.hasMatch(model) &&
              values is Map &&
              values.length == 1 &&
              values['context'] is int &&
              strataWindows.contains(values['context']) ||
          params['key'] == 'ollama' &&
              ollamaProbeName(model) &&
              values is Map &&
              values.keys.every((k) => _ollamaKeys.contains(k))) &&
      values is Map &&
      values.isNotEmpty &&
      values.length <= 32 &&
      values.keys.every((k) => k is String) &&
      values.values.every((v) => v == null || v is int || v is String);
}

String? _file(ProviderConfigFiles store, RuntimeRecord rt, String model) {
  final folder = store.files.expand(rt.modelsDir);
  final path = store.context.llamaModelFile(folder, model);
  if (path == null ||
      store.files.credential(path) ||
      !path.toLowerCase().endsWith('.gguf') ||
      RegExp(r'-\d{5}-of-\d{5}\.gguf$').hasMatch(path)) {
    return null;
  }
  final file = File(path).resolveSymbolicLinksSync();
  // Context discovery permits prefix matches. A test must have an exact file.
  if (folder.isNotEmpty) {
    final exact = File(p.join(folder, '$model.gguf'));
    if (!exact.existsSync() || exact.resolveSymbolicLinksSync() != file) {
      return null;
    }
  }
  return store.files.credential(file) ? null : file;
}

/// Compare the cached configuration with a fresh scan in the worker. Exclude
/// live counters, but include the files and build on both sides of inference.
String draftRevision(
  ProviderConfigFiles store,
  RuntimeRecord rt,
  Map facts,
  String model,
) {
  final file = rt.key == 'ollama' ? null : _file(store, rt, model);
  final inputs = [
    facts['build_mark'],
    if (rt.key == 'ollama') _ollamaSignature(store, rt, model),
    configModel(facts, model),
    (facts['settings'] as Map)[model],
    facts['defaults'],
    for (final path in [...store.paths(rt, model).values, ?file])
      [path, store.files.posix.lstatFull(path)?.signature.toString()],
  ];
  return sha256.convert(utf8.encode(jsonEncode(inputs))).toString();
}

/// Derive arguments from the exact in-memory INI that Preview would write.
/// Never forward arbitrary INI options, endpoints, or model locations.
({List<String> args, int context}) draftOptions(
  ProviderConfigFiles store,
  Map facts,
  String model,
  String file,
  String next,
  Map values,
) {
  final raw = ContextReader.llamaEffective(next, model);
  final math = ConfigMath(facts, model);
  const supported = {
    'ctx-size',
    'parallel',
    'gpu-layers',
    'cache-type-k',
    'cache-type-v',
    'flash-attn',
    'batch-size',
    'ubatch-size',
    'threads',
  };
  if (raw.keys.any((key) => key != 'model' && !supported.contains(key)) ||
      !raw.containsKey('ctx-size') ||
      !raw.containsKey('parallel')) {
    throw const FormatException('unsupported');
  }
  if (raw['model'] case final String declared) {
    final path = store.context.llamaPresetPath(declared);
    try {
      if (path == null || File(path).resolveSymbolicLinksSync() != file) {
        throw const FormatException('unsupported');
      }
    } on FileSystemException {
      throw const FormatException('unsupported');
    }
  }
  final settings = <String, dynamic>{
    for (final field in math.schema)
      field['id'] as String: store.typed(field, raw[field['wire']]),
  };
  final expected = math.effective(values);
  if (settings.entries.any((e) => e.value != expected[e.key])) {
    throw const FormatException('changed');
  }
  final check = math.validate(settings);
  if ((check['errors'] as List).isNotEmpty ||
      settings['parallel'] != 1 ||
      configInt(settings['ctx-size']) < 1024 ||
      configInt(settings['ctx-size']) > math.trained ||
      configInt(settings['ubatch-size']) > configInt(settings['batch-size'])) {
    throw const FormatException('unsupported');
  }
  return (
    context: settings['ctx-size'] as int,
    args: [
      '--model',
      file,
      for (final key in supported)
        if (key != 'ctx-size' && key != 'parallel' && raw.containsKey(key)) ...[
          '--$key',
          '${settings[key]}',
        ],
    ],
  );
}

/// Match the monitored card to a single advertised device. A Vulkan iGPU can
/// advertise shared system RAM, which must not count as spare dedicated VRAM.
String? draftDevice(String devices, int bytes) {
  if (bytes <= 0) return null;
  final matches =
      RegExp(
            r'^((?:Vulkan|ROCm|CUDA|SYCL)\d+):[^\n]*\((\d+) MiB, \d+ MiB free\)$',
            multiLine: true,
          )
          .allMatches(devices)
          .where((m) => int.tryParse(m.group(2)!) == bytes ~/ (1 << 20))
          .toList();
  return matches.length == 1 ? matches.single.group(1) : null;
}

bool draftFits(ConfigMath math, Map values, Map sensors) {
  final fit = math.fit(values);
  final total = configInt(fit['total']);
  final free =
      configInt(sensors['vram_total']) - configInt(sensors['vram_used']);
  final weights = configInt(math.target['size']);
  final cpuWeights = weights - configInt(fit['weights']);
  return fit['basis'] == 'vram' &&
      weights > 0 &&
      configInt(fit['kv']) > 0 &&
      configInt(math.hardware['vram_total']) == sensors['vram_total'] &&
      configInt(sensors['gpu_busy_percent'], 100) < 30 &&
      sensors['vram_used'] is int &&
      total > 0 &&
      total <= configInt(fit['available']) &&
      total <= free &&
      cpuWeights + configInt(fit['kv']) + tuneMargin <=
          configInt(math.hardware['ram_available']);
}

typedef DraftOptions = ({List<String> args, int context});
typedef DraftRun =
    Future<Map<String, dynamic>> Function(
      DraftOptions options,
      DraftChallenge challenge,
      void Function(double) progress,
    );

/// The private server is torn down before starting the next one. Never
/// return a partial pair, even if the second run is refused.
Future<Map<String, dynamic>> compareDrafts({
  required DraftOptions current,
  required DraftOptions draft,
  required DraftRun run,
  required void Function(double) progress,
  required String? Function() preflight,
  required bool Function() unchanged,
  Duration cooldown = const Duration(seconds: 2),
}) async {
  final target = math.min(
    32768,
    math.min(current.context, draft.context) - 256,
  );
  final challenge = DraftChallenge(target);
  final rows = <String, dynamic>{};
  for (final entry in {'current': current, 'draft': draft}.entries) {
    final second = entry.key == 'draft';
    if (second) await Future<void>.delayed(cooldown);
    if (!unchanged()) return {'refused': 'changed'};
    if (preflight() case final String reason) return {'refused': reason};
    final result = await run(
      entry.value,
      challenge,
      (x) => progress((second ? .5 : 0) + x * .5),
    );
    if (!unchanged()) return {'refused': 'changed'};
    if (result['refused'] case final String reason) return {'refused': reason};
    final hits = result['retrieved'];
    if (result['context'] != entry.value.context ||
        result['tested_tokens'] != target ||
        result['complete'] != (target == entry.value.context - 256) ||
        result['rounds'] != 3 ||
        hits is! List ||
        hits.length != 3 ||
        !hits.every((e) => e is bool)) {
      return {'refused': 'probe'};
    }
    rows[entry.key] = result;
  }
  return rows;
}

Future<Map<String, dynamic>> validateDraft(
  ScanFiles files,
  Map request,
  void Function(double) progress,
) async {
  final params = Map.of(request);
  final revision = params.remove('_revision');
  if (revision is! String || !validDraftRequest(params)) {
    throw const FormatException('Invalid draft test');
  }
  final model = params['model'] as String;
  final values = params['values'] as Map;
  final scans = ProviderScans(files);
  final store = ProviderConfigFiles(
    files,
    ConfigFiles(Posix(), files.identity.home),
  );
  final rt = scans
      .scan()
      .where((r) => r.key == params['key'] && r.installed)
      .firstOrNull;
  if (rt == null || !rt.models.contains(model)) return {'refused': 'changed'};
  try {
    if (rt.key == 'strata') {
      return await compareStrata(
        files,
        model,
        values['context'] as int,
        revision,
        progress,
      );
    }
    if (rt.key == 'ollama') {
      return await _validateOllama(
        store,
        rt,
        model,
        values,
        params['compare'] == true,
        revision,
        progress,
      );
    }
    final tuner = LlamaTuner(
      home: files.identity.home,
      environment: files.identity.environment,
    );
    final built = await tuner.build();
    if (built == null || built.script) return {'refused': 'unsupported'};
    final facts = await store.collect(rt, built: built);
    if (!store.canWrite(facts, model) ||
        draftRevision(store, rt, facts, model) != revision) {
      return {'refused': 'changed'};
    }
    final file = _file(store, rt, model);
    final math = ConfigMath(facts, model);
    final check = math.validate(values);
    if (file == null || (check['errors'] as List).isNotEmpty) {
      return {'refused': 'unsupported'};
    }
    final path = store.paths(rt, model)['main']!;
    DraftOptions optionsFor(Map edits) {
      // Preview also migrates flags from an owned launcher. Passing empty
      // edits yields the current effective settings without writing them.
      final change = store
          .changes(rt, model, edits)
          .where((e) => e.path == path)
          .firstOrNull;
      return draftOptions(
        store,
        facts,
        model,
        file,
        change?.next ?? store.read(path),
        edits,
      );
    }

    final draft = optionsFor(values);
    final sensors = readTuningSensors().readings;
    final device = draftDevice(built.devices, configInt(sensors['vram_total']));
    if (device == null) return {'refused': 'unsupported'};
    final binary = File(built.binary).resolveSymbolicLinksSync();
    final signature = files.posix.signature(binary);
    bool unchanged() =>
        draftRevision(store, rt, facts, model) == revision &&
        File(built.binary).resolveSymbolicLinksSync() == binary &&
        signature != null &&
        const ListEquality<int>().equals(
          files.posix.signature(binary),
          signature,
        );
    Future<Map<String, dynamic>> launch(
      DraftOptions options,
      DraftChallenge? challenge,
      void Function(double) report,
    ) async {
      final result = await probeDraft(
        binary,
        built.environment,
        [...options.args, '--device', device],
        options.context,
        report,
        challenge: challenge,
      );
      return result.containsKey('refused')
          ? result
          : {...result, 'device': device};
    }

    if (params['compare'] == true) {
      final current = optionsFor(const {});
      return await compareDrafts(
        current: current,
        draft: draft,
        run: launch,
        progress: progress,
        unchanged: unchanged,
        preflight: () {
          final sample = readTuningSensors();
          if (sample.hot) return 'thermal';
          if (!draftFits(math, const {}, sample.readings) ||
              !draftFits(math, values, sample.readings)) {
            return 'capacity';
          }
          return null;
        },
      );
    }
    if (!draftFits(math, values, sensors)) return {'refused': 'capacity'};
    final result = await launch(draft, null, progress);
    return unchanged() ? result : {'refused': 'changed'};
  } on FormatException catch (error) {
    return {'refused': error.message == 'changed' ? 'changed' : 'unsupported'};
  } on IOException {
    return {'refused': 'probe'};
  }
}
