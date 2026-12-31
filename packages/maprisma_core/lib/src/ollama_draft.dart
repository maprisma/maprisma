part of 'draft_validation.dart';

const _context = 'OLLAMA_CONTEXT_LENGTH';
const _cache = 'OLLAMA_KV_CACHE_TYPE';
const _flash = 'OLLAMA_FLASH_ATTENTION';
const _parallel = 'OLLAMA_NUM_PARALLEL';
const _loaded = 'OLLAMA_MAX_LOADED_MODELS';
const _ollamaKeys = {_context, _cache, _flash, _parallel, _loaded};

OllamaProbe _probe(ProviderConfigFiles store, RuntimeRecord rt, String model) =>
    OllamaProbe(store.files, store.files.expand(rt.modelsDir), model);

List<Object>? _ollamaSignature(
  ProviderConfigFiles store,
  RuntimeRecord rt,
  String model,
) {
  try {
    return _probe(store, rt, model).identity;
  } on IOException {
    return null;
  } on FormatException {
    return null;
  }
}

/// The schema's fallback context is not evidence of a saved window. Only
/// send explicit settings and bound concurrency in the disposable service.
Map<String, String> ollamaOptions(ConfigMath config, Map edits) {
  final values = {...config.displayCurrent, ...edits};
  final size = values[_context];
  if (size is! int ||
      size < 2048 ||
      size > config.trained ||
      (values[_parallel] ?? 1) != 1 ||
      (values[_loaded] ?? 1) != 1 ||
      !const {null, 'f16', 'q8_0', 'q4_0'}.contains(values[_cache]) ||
      !const {null, '0', '1'}.contains(values[_flash]) ||
      (values[_cache] ?? 'f16') != 'f16' && values[_flash] != '1' ||
      edits.keys.any((key) => !_ollamaKeys.contains(key))) {
    throw const FormatException('unsupported');
  }
  return {
    _context: '$size',
    _parallel: '1',
    _loaded: '1',
    for (final key in [_cache, _flash])
      if (values[key] != null) key: values[key] as String,
  };
}

Future<Map<String, dynamic>> _validateOllama(
  ProviderConfigFiles store,
  RuntimeRecord rt,
  String model,
  Map edits,
  bool compare,
  String revision,
  void Function(double) progress,
) async {
  final facts = await store.collect(rt);
  bool unchanged() => draftRevision(store, rt, facts, model) == revision;
  if (!store.canWrite(facts, model) || !unchanged()) {
    return {'refused': 'changed'};
  }
  final probe = _probe(store, rt, model);
  final mathConfig = ConfigMath(facts, model);
  if ((mathConfig.validate(edits)['errors'] as List).isNotEmpty) {
    return {'refused': 'unsupported'};
  }
  final settings = {
    if (compare) 'current': ollamaOptions(mathConfig, const {}),
    'draft': ollamaOptions(mathConfig, edits),
  };
  final smaller = settings.values
      .map((s) => int.parse(s[_context]!))
      .reduce(math.min);
  final random = math.Random.secure();
  final codes = <String>{};
  while (codes.length < 3) {
    codes.add((10000 + random.nextInt(90000)).toString());
  }
  // With only one mounted tag the largest installed sibling is irrelevant.
  // Reserve the uncompressed cache even when a backend may quantize it.
  final isolated = ConfigMath({
    ...facts,
    'models': [mathConfig.target],
  }, model);
  final rows = <String, dynamic>{};
  for (final entry in settings.entries) {
    if (rows.isNotEmpty) await Future<void>.delayed(const Duration(seconds: 2));
    if (!unchanged()) return {'refused': 'changed'};
    final sample = readTuningSensors();
    if (sample.hot) return {'refused': 'thermal'};
    for (final setting in settings.values) {
      final guard = {
        _context: int.parse(setting[_context]!),
        _cache: 'f16',
        _parallel: 1,
        _loaded: 1,
      };
      if (!draftFits(isolated, guard, sample.readings)) {
        return {'refused': 'capacity'};
      }
    }
    final row = await probeOllama(
      probe,
      model,
      entry.value,
      smaller,
      codes.toList(),
      (f) => progress((rows.length + f) / settings.length),
    );
    if (!unchanged()) return {'refused': 'changed'};
    if (row.containsKey('refused')) return row;
    final tokens = row['tested_tokens'];
    if (tokens is! int ||
        tokens <= 0 ||
        tokens > math.min(32768, smaller - 256) ||
        rows.isNotEmpty && rows['current']['tested_tokens'] != tokens) {
      return {'refused': 'probe'};
    }
    rows[entry.key] = row;
  }
  return compare ? rows : rows['draft'] as Map<String, dynamic>;
}
