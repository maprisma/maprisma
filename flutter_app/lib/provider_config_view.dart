import 'setup_view.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:maprisma_core/maprisma_core.dart'
    show configModel, configInt, openWebPage, smartSource;
import 'package:maprisma_ui/voice.dart';
import 'app_look.dart';
import 'core_client.g.dart';
import 'backend.dart' show failureText;
import 'task_card.dart';

part 'provider_draft_test.dart';

/// The draft outlives a review, so Cancel preserves edits and AI provenance.
class ProviderConfigurationView extends StatefulWidget {
  const ProviderConfigurationView({
    super.key,
    required this.facts,
    required this.client,
    required this.draft,
    required this.tr,
    required this.onClose,
    required this.onApply,
    this.onUndo,
    this.onTune,
  });
  final Map<String, dynamic> facts, draft;
  final CoreClient client;
  final String Function(String) tr;
  final VoidCallback onClose;
  final Future<bool> Function(
    Map<String, dynamic> plan,
    Map<String, dynamic> options,
  )
  onApply;
  final Future<bool> Function(String undo)? onUndo;
  final void Function(List<String>? models)? onTune;
  @override
  State<ProviderConfigurationView> createState() =>
      _ProviderConfigurationViewState();
}

class _ProviderConfigurationViewState extends State<ProviderConfigurationView> {
  late Map<String, dynamic> _facts;
  Map<String, dynamic> get draft => widget.draft;
  Map<String, dynamic> get values => draft['values'] as Map<String, dynamic>;
  String get model => '${draft['model'] ?? _facts['model']}';
  String get profile =>
      '${draft['profile'] ?? _facts['profile'] ?? 'balanced'}';
  String get providerKey => '${_facts['key']}';
  String tr(String value) => widget.tr(value);
  final _confirmation = GlobalKey();
  final _focus = TextEditingController();
  final _focusNode = FocusNode();
  final _editors = <String, TextEditingController>{};
  String _partial = '', _message = '';
  String? _task, _helper;
  bool _working = false, _checking = false, _advanced = false, _web = false;
  int _generation = 0, _validation = 0;
  Timer? _debounce;
  Map<String, dynamic> _check = {};
  VoiceStatus _voice = VoiceStatus.missing;
  List<Map> get schema => (_facts['schema'] as List? ?? const []).cast<Map>();
  List<Map> get helpers => (_facts['helpers'] as List? ?? const []).cast<Map>();
  Map get helper =>
      helpers.where((h) => h['command'] == _helper).firstOrNull ?? const {};
  Map get current => _facts['current'] as Map? ?? const {};
  String? get contextId =>
      schema.where((s) => s['role'] == 'context').firstOrNull?['id'] as String?;
  bool get needsConsent {
    final id = contextId;
    if (id == null ||
        values[id] is! int ||
        values[id] == draft['_approvedContext']) {
      return false;
    }
    final next = values[id] as int;
    final now = current[id];
    return next > 0 &&
        (now is int && (now == 0 || next < now) ||
            draft['config_proposal'] != null &&
                next < configInt(recommended(id)['recommended']));
  }

  bool get writable => _facts['writable'] == true;
  List get errors => _check['errors'] as List? ?? const [];
  List get warnings => _check['warnings'] as List? ?? const [];
  Map get fit => _check['fit'] as Map? ?? _facts['fit'] as Map? ?? const {};
  bool get changed =>
      values.entries.any((e) => e.value == null || e.value != current[e.key]);
  @override
  void initState() {
    super.initState();
    _facts = draft['_facts'] as Map<String, dynamic>? ?? widget.facts;
    _testModel = widget.facts['testModel'] as String?;
    draft.putIfAbsent('values', () => <String, dynamic>{});
    draft['values'] = Map<String, dynamic>.from(draft['values'] as Map);
    _helper = helpers.firstOrNull?['command'] as String?;
    _voiceStatus();
    final reload = draft.remove('_reload');
    if (reload == true || reload == 'facts') {
      unawaited(_load(model, profile, preserveDraft: reload == 'facts'));
    } else {
      _validate(rebuild: false);
    }
  }

  Future<void> _voiceStatus() async {
    final status = await VoiceInput.available(fresh: true);
    if (mounted) setState(() => _voice = status);
  }

  @override
  void dispose() {
    _generation++;
    _validation++;
    _debounce?.cancel();
    final task = _task;
    if (task != null) {
      unawaited(
        widget.client
            .tasksCancel(task: task)
            .catchError((_) => <String, dynamic>{}),
      );
    }
    for (final controller in _editors.values) {
      controller.dispose();
    }
    _focus.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _job(
    Future<Map<String, dynamic>> started,
    int generation, {
    void Function(Map status)? onProgress,
  }) async {
    final client = widget.client;
    final first = await started;
    if (onProgress != null && first['error'] == 'stale') {
      return {'refused': 'changed'};
    }
    if (first['task'] is! String) {
      throw StateError('${first['error'] ?? 'No configuration task'}');
    }
    final task = first['task'] as String;
    if (!mounted || generation != _generation) {
      await client.tasksCancel(task: task);
      throw StateError('Stopped');
    }
    _task = task;
    try {
      while (mounted && generation == _generation) {
        final status = await client.tasksStatus(task: task);
        if (!mounted || generation != _generation) throw StateError('Stopped');
        if (status['state'] == 'done') {
          return Map<String, dynamic>.from(status['result'] as Map);
        }
        if (status['state'] != 'running') {
          throw StateError('${status['text'] ?? 'Stopped'}');
        }
        onProgress?.call(status);
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      throw StateError('Stopped');
    } catch (_) {
      if (onProgress != null && mounted && _task == task) {
        unawaited(
          client.tasksCancel(task: task).catchError((_) => <String, dynamic>{}),
        );
      }
      rethrow;
    } finally {
      if (_task == task) _task = null;
    }
  }

  bool _testingDraft = false, _comparingDraft = false;
  Map? _draftResult, _draftMonitor;
  double? _draftProgress;

  List<String> get _modelNames => [
    for (final entry
        in (_facts['models'] as List? ?? const []).whereType<Map>())
      if (entry['name'] case final String name when name.trim().isNotEmpty)
        name,
  ];

  // Global providers still need a specific model for the private test.
  // Keep the configuration scope empty for validation, preview and apply.
  String get _selectedTestModel {
    if (schema.firstOrNull?['scope'] != 'global') return model;
    final names = _modelNames;
    if (_agentBound || names.contains(_testModel)) return _testModel ?? '';
    return names.firstOrNull ?? '';
  }

  bool get _ollama => providerKey == 'ollama';

  // Strata exposes a read-only launch preset. The selected size is transient
  // and must never enter the global configuration or its editable values.
  int? _strataTarget;

  _StrataComparison? get _strataComparison {
    if (!Platform.isLinux ||
        providerKey != 'strata' ||
        writable ||
        profile == 'several_agents' ||
        _missingModel ||
        schema.firstOrNull?['scope'] != 'global') {
      return null;
    }
    final selected = _selectedTestModel;
    if (selected.isEmpty || selected == '*') return null;
    final entry = (_facts['models'] as List? ?? const [])
        .whereType<Map>()
        .where((m) => m['name'] == selected)
        .singleOrNull;
    final saved = entry?['comparison_context'];
    final advertised = entry?['comparison_targets'];
    const sizes = [32768, 65536, 131072];
    if (saved is! int || !sizes.contains(saved) || advertised is! List) {
      return null;
    }
    final available = advertised.whereType<int>().toSet();
    final targets = [
      for (final n in sizes)
        if (n != saved && available.contains(n)) n,
    ];
    if (targets.isEmpty) return null;
    return (
      saved: saved,
      targets: targets,
      target: targets.contains(_strataTarget) ? _strataTarget! : targets.first,
    );
  }

  bool get _draftEligible {
    if (!Platform.isLinux ||
        !writable ||
        _missingModel ||
        !schema.any((s) => s['verified'] == true)) {
      return false;
    }
    final global = schema.firstOrNull?['scope'] == 'global';
    if (_ollama) {
      if (!global || model.isNotEmpty || profile == 'several_agents') {
        return false;
      }
    } else if (providerKey != 'llamacpp' || global) {
      return false;
    }
    final selected = _selectedTestModel;
    return selected.isNotEmpty &&
        selected != '*' &&
        _modelNames.where((name) => name == selected).length == 1;
  }

  bool _ollamaReady(Map edits) {
    Object? effective(String key) =>
        edits.containsKey(key) ? edits[key] : current[key];
    final context = effective('OLLAMA_CONTEXT_LENGTH');
    return context is int &&
        context >= 2048 &&
        (effective('OLLAMA_NUM_PARALLEL') ?? 1) == 1 &&
        (effective('OLLAMA_MAX_LOADED_MODELS') ?? 1) == 1;
  }

  bool get _draftReady {
    if (_ollama) return _ollamaReady(values);
    // A null edit removes an override. The UI doesn't receive inherited
    // values, so leave those checks to the worker reading the pending INI.
    bool valid(String key, bool Function(int) accepts) {
      final edited = values.containsKey(key);
      final value = edited ? values[key] : current[key];
      return edited && value == null || value is int && accepts(value);
    }

    return valid('ctx-size', (n) => n > 0) && valid('parallel', (n) => n == 1);
  }

  bool get _canTestDraft =>
      _draftEligible && _draftReady && changed && _canRunTest;

  bool get _canRunTest =>
      !_working && !_checking && errors.isEmpty && _message.isEmpty;

  bool get _baselineReady => _ollama
      ? _ollamaReady(const {})
      : configInt(current['ctx-size']) >= 1024 && current['parallel'] == 1;

  Future<void> _testDraft({bool compare = false}) async {
    final strata = _strataComparison;
    if (strata != null) {
      if (!compare || !_canRunTest) return;
    } else if (!_canTestDraft || compare && !_baselineReady) {
      return;
    }
    final pending = strata == null
        ? Map.of(values)
        : <String, dynamic>{'context': strata.target};
    final selected = _selectedTestModel, goal = profile;
    final key = strata != null
        ? 'context'
        : _ollama
        ? 'OLLAMA_CONTEXT_LENGTH'
        : 'ctx-size';
    final baseline = strata?.saved ?? current[key];
    final expected = pending.containsKey(key) ? pending[key] : baseline;
    final generation = ++_generation, validation = _validation;
    bool active() => mounted && generation == _generation && _testingDraft;
    setState(() {
      _working = _testingDraft = true;
      _comparingDraft = compare;
      _draftProgress = null;
      _draftMonitor = _draftResult = null;
    });
    var ticks = 0, sampling = false;
    Future<void> readSensors() async {
      sampling = true;
      try {
        final monitor = await widget.client.modelsMonitor(key: providerKey);
        if (active() && monitor['current'] is Map) {
          setState(() => _draftMonitor = {'current': monitor['current']});
        }
      } catch (_) {
        // The worker enforces its own temperature guard.
      } finally {
        sampling = false;
      }
    }

    Map result;
    try {
      result = await _job(
        widget.client.modelsValidateDraft(
          key: providerKey,
          model: selected,
          values: pending,
          compare: compare ? true : null,
        ),
        generation,
        onProgress: (status) {
          final fraction = status['fraction'];
          if (fraction is num && fraction.isFinite && fraction > 0) {
            setState(() => _draftProgress = fraction.clamp(0, 1).toDouble());
          }
          if (ticks++ % 5 == 0 && !sampling) unawaited(readSensors());
        },
      );
    } catch (_) {
      result = const {'refused': 'probe'};
    }
    if (!active()) return;
    final selectedSizes = _strataComparison;
    final same =
        validation == _validation &&
        selected == _selectedTestModel &&
        goal == profile &&
        (strata == null
            ? mapEquals(pending, values)
            : strata.target == selectedSizes?.target &&
                  strata.saved == selectedSizes?.saved);
    if (result['refused'] != null) {
      result = {'refused': result['refused']};
    } else if (compare
        ? !_DraftTestCard.validComparison(
            result,
            baseline,
            expected,
            provider: providerKey,
          )
        : result.containsKey('current') ||
              result.containsKey('draft') ||
              _ollama &&
                  !_DraftTestCard.validSampleRow(
                    result,
                    expected,
                    providerKey,
                  )) {
      result = const {'refused': 'probe'};
    }
    final stale = same && result['refused'] == 'changed';
    if (stale) _staleAsk();
    setState(() {
      _testingDraft = _working = false;
      _draftResult = same && !(stale && strata != null) ? result : null;
    });
  }

  bool get _agentBound => widget.facts['testModel'] is String;
  String? _testModel;
  Map<String, dynamic>? _measurement;
  bool _measuring = false;
  Future<void> _measure(String name) async {
    final generation = ++_generation;
    setState(() {
      _working = true;
      _measuring = true;
      _measurement = null;
    });
    try {
      final result = await _job(
        widget.client.modelsMeasure(
          key: providerKey,
          model: name,
          profile: profile,
        ),
        generation,
      );
      if (mounted && generation == _generation) {
        setState(() => _measurement = result);
      }
    } on Object {
      if (mounted && generation == _generation) {
        setState(
          () => _measurement = {'refused': 'Could not verify a local result'},
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _working = false;
          _measuring = false;
        });
      }
    }
  }

  Widget _providerTest() {
    final names = _modelNames.toSet();
    final selected = _selectedTestModel;
    if (!names.contains(selected) ||
        _missingModel ||
        profile == 'several_agents') {
      return const SizedBox.shrink();
    }
    final global = schema.first['scope'] == 'global';
    final strata = providerKey == 'strata', ollama = providerKey == 'ollama';
    final result = _measurement;
    final samples = (result?['samples'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (global)
            DropdownButtonFormField<String>(
              key: ValueKey('benchmark-model-$selected'),
              initialValue: selected,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Model')),
              items: [
                for (final name in names)
                  DropdownMenuItem(
                    value: name,
                    child: Text(name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _working || _agentBound
                  ? null
                  : (v) => setState(() {
                      _testModel = v;
                      _strataTarget = null;
                      _draftResult = null;
                      _measurement = null;
                    }),
            ),
          Text(
            tr(
              strata
                  ? 'Strata tests this profile for about 20 minutes without saving a preset.'
                  : ollama
                  ? 'Start Ollama with no model loaded. Test context sizes for this model. Changes to the draft affect all Ollama models.'
                  : 'Load this model first. Compare short and long requests on the local server.',
            ),
          ),
          if (_measuring) const LinearProgressIndicator(),
          TextButton(
            key: const ValueKey('provider-measure'),
            onPressed: _measuring
                ? _cancel
                : _working
                ? null
                : () => _measure(selected),
            child: Text(
              tr(
                _measuring
                    ? 'Cancel'
                    : strata || ollama
                    ? 'Measure and tune'
                    : 'Test model',
              ),
            ),
          ),
          if (result?['refused'] is String)
            Text(tr(result!['refused'] as String)),
          for (final sample in samples)
            Text(
              [
                if (sample['ctx'] != null) '${tr('Context')} ${sample['ctx']}',
                if (sample['gpu'] != null) "GPU ${sample['gpu']}%",
                if (sample['input'] != null)
                  "${tr('Prompt')} ${sample['input']}",
                "${(sample['tg'] as num).toStringAsFixed(1)} ${tr('tokens/s')}",
              ].join(' · '),
            ),
          if (strata && samples.isNotEmpty)
            SelectableText(
              "${tr(result?['improved'] == true ? 'Faster settings found' : 'Current settings confirmed')} · strata tune report",
            ),
          if (ollama &&
              contextId != null &&
              writable &&
              result?['recommended'] is int)
            TextButton(
              key: const ValueKey('use-tested-context'),
              onPressed: _working
                  ? null
                  : () {
                      _edit(contextId!, result!['recommended']);
                      _syncEditors();
                    },
              child: Text(
                "${tr('Use tested context in draft')} · ${result?['recommended']}",
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _cancel() async {
    _generation++;
    final task = _task;
    _task = null;
    var cancelled = true;
    try {
      if (task != null) await widget.client.tasksCancel(task: task);
    } catch (_) {
      cancelled = false;
    }
    if (mounted) {
      setState(() {
        if (_testingDraft) {
          _draftResult = cancelled
              ? const {'cancelled': true}
              : const {'refused': 'probe'};
          _testingDraft = false;
        }
        _working = false;
        _measuring = false;
      });
    }
  }

  // The dialog may outlive a provider panel or a reload. Only the exact
  // benchmark target can fill a clean draft, never switch to a fallback model.
  VoidCallback? _benchmarkDraft(String name, String goal, int generation) {
    bool ready() =>
        mounted &&
        generation == _generation &&
        providerKey == widget.facts['key'] &&
        !_working &&
        !_checking &&
        !_missingModel &&
        _message.isEmpty &&
        errors.isEmpty &&
        writable &&
        values.isEmpty &&
        draft['config_proposal'] == null &&
        schema.any(
          (field) =>
              field['verified'] == true &&
              (goal != 'several_agents' || field['role'] == 'parallel'),
        ) &&
        (!_agentBound || _testModel == name) &&
        configModel(
              _facts,
              schema.firstOrNull?['scope'] == 'global' ? '' : name,
            )['name'] ==
            name;
    if (!ready()) return null;
    return () {
      if (!ready()) return;
      final selected = schema.first['scope'] == 'global' ? '' : name;
      unawaited(_load(selected, goal, fill: true, benchmarkModel: name));
    };
  }

  Future<void> _load(
    String nextModel,
    String nextProfile, {
    bool preserveDraft = false,
    bool fill = false,
    String? benchmarkModel,
  }) async {
    final generation = ++_generation;
    _measurement = null;
    _strataTarget = null;
    _draftResult = null;
    if (!preserveDraft) _dropProposal();
    setState(() {
      _working = true;
      _message = '';
    });
    try {
      final facts = await _job(
        widget.client.modelsConfig(
          key: providerKey,
          model: nextModel,
          profile: nextProfile,
        ),
        generation,
      );
      if (!mounted || generation != _generation) return;
      if (benchmarkModel != null &&
          (facts['key'] != providerKey ||
              facts['model'] != nextModel ||
              facts['profile'] != nextProfile ||
              draft['config_proposal'] != null ||
              facts['writable'] != true ||
              values.isNotEmpty ||
              configModel(facts, nextModel)['name'] != benchmarkModel)) {
        setState(
          () => _message = tr('Read the configuration again before applying.'),
        );
        return;
      }
      setState(() {
        _facts = facts;
        draft['_facts'] = facts;
        draft['model'] = facts['model'];
        draft['profile'] = nextProfile;
        if (!preserveDraft) {
          draft['values'] = fill && !_missingModel
              ? _suggested()
              : <String, dynamic>{};
          draft.remove('reasons');
        }
        _check = {};
        _helper = helpers.any((h) => h['command'] == _helper)
            ? _helper
            : helpers.firstOrNull?['command'] as String?;
        if (helper['web_search'] != true) _web = false;
        _syncEditors();
      });
      _validate();
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _message = tr('Configuration could not be read.'));
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _working = false);
      }
    }
  }

  void _syncEditors() {
    for (final s in schema) {
      final id = '${s['id']}',
          v = values.containsKey(id) ? values[id] : current[id];
      final controller = _editors[id];
      if (controller != null) controller.text = v is num ? '$v' : '';
    }
  }

  void _dropProposal() {
    draft.remove('_approvedContext');
    draft.remove('config_proposal');
    draft.remove('reasons');
    draft.remove('summary');
    draft.remove('sources');
  }

  void _edit(String id, dynamic value) {
    setState(() {
      _dropProposal();
      values[id] = value;
      if (id == contextId && _advanced && needsConsent) {
        draft['_approvedContext'] = value;
      }
    });
    _validate();
  }

  void _useDefault(String id) {
    final overrides = _facts['overrides'] as List?;
    if (overrides != null && !overrides.contains(id)) {
      setState(() {
        _dropProposal();
        values.remove(id);
        _syncEditors();
      });
      _validate();
    } else {
      _edit(id, null);
      _syncEditors();
    }
  }

  bool get _missingModel =>
      (schema.firstOrNull?['scope'] == 'per_model' && model.isEmpty) ||
      (_agentBound &&
          (schema.firstOrNull?['scope'] == 'global'
              ? !(_facts['models'] as List? ?? const []).whereType<Map>().any(
                  (item) => item['name'] == _testModel,
                )
              : model != _testModel));
  void _validate({bool rebuild = true}) {
    _draftResult = null;
    _debounce?.cancel();
    final generation = ++_validation;
    if (rebuild) {
      setState(() => _checking = true);
    } else {
      _checking = true;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      try {
        final result = await widget.client.modelsConfigCheck(
          key: providerKey,
          model: model,
          values: Map.of(values),
        );
        if (!mounted || generation != _validation) return;
        setState(() {
          _check = result;
          _checking = false;
          if (result['error'] == 'stale') {
            _check = {
              'errors': [
                {'text': _staleMessage},
              ],
            };
            _message = tr(_staleMessage);
          }
        });
      } catch (_) {
        if (mounted && generation == _validation) {
          setState(() {
            _checking = false;
            _message = tr('Configuration could not be checked.');
            _check = {
              'errors': [
                {'text': _message},
              ],
            };
          });
        }
      }
    });
  }

  bool get _hasEstimate =>
      contextId != null &&
      recommended(contextId!)['source'] != 'default' &&
      recommended(contextId!)['recommended'] is int;
  bool get _hasMemoryData {
    final target = configModel(_facts, model);
    return configInt(target['size']) > 0 &&
        (target['meta'] as Map? ?? const {}).isNotEmpty;
  }

  Map<String, dynamic> _suggested() => !_hasEstimate
      ? {}
      : {
          for (final r
              in (_facts['recommended'] as List? ?? const []).cast<Map>())
            if (schema.any((s) => s['id'] == r['id'] && s['verified'] == true))
              '${r['id']}': r['recommended'],
        };

  void _recommended() {
    setState(() {
      _dropProposal();
      draft['values'] = _suggested();
      _syncEditors();
    });
    _validate();
  }

  Widget _goals() {
    const choices = {
      'balanced': (
        'Everyday use',
        'Balance response speed and memory use for everyday work.',
      ),
      'fast': (
        'Quick replies',
        'Prioritize how quickly the model writes its reply.',
      ),
      'sustained': (
        'Long runs',
        'Use smaller batches to keep the PC responsive during long tasks.',
      ),
      'long_context': (
        'Large documents',
        'Compress stored text where supported. More fits, but answers may be less precise.',
      ),
      'coding': ('Coding', 'Favor prompt processing for code and tool output.'),
      'quiet': (
        'Cool and quiet',
        'Reduce CPU threads and batch sizes where supported.',
      ),
      'several_agents': (
        'Several agents',
        'Share memory across simultaneous requests. Each agent may have less room.',
      ),
    };
    final field = schema.where((s) => s['role'] == 'context').firstOrNull;
    final id = field?['id'];
    final proposed = id == null ? null : recommended('$id')['recommended'];
    final global = schema.firstOrNull?['scope'] == 'global';
    final batch = profile == 'several_agents';
    final target = configModel(_facts, model);
    final meta = target['meta'] as Map? ?? const {};
    final trained = configInt(
      meta['${meta['general.architecture']}.context_length'],
    );
    final parallel = schema
        .where((s) => s['role'] == 'parallel')
        .firstOrNull?['id'];
    final slots = configInt(recommended('$parallel')['recommended'], 1);
    final shared = const {
      'ini_defaults',
      'jan_pair',
    }.contains(schema.firstOrNull?['writer']);
    final estimate = _facts['fit'] as Map? ?? const {};
    final fits =
        configInt(estimate['available']) > 0 &&
        configInt(estimate['total']) <= configInt(estimate['available']);
    String number(int n) => MaterialLocalizations.of(context).formatDecimal(n);

    String window(dynamic n) =>
        n is int && n > 0 ? number(n) : tr('Engine default');
    final hasBatch = schema.any(
      (s) => s['role'] == 'ubatch' && s['verified'] == true,
    );
    return SectionCard(
      title: tr('What do you want to do?'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.sm,
        children: [
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            children: [
              for (final e in choices.entries)
                if (e.key != 'several_agents' ||
                    schema.any(
                      (s) => s['role'] == 'parallel' && s['verified'] == true,
                    ))
                  ChoiceChip(
                    key: ValueKey('profile-${e.key}'),
                    label: Text(tr(e.value.$1)),
                    selected: profile == e.key,
                    onSelected: _working
                        ? null
                        : (_) => _load(model, e.key, fill: true),
                  ),
            ],
          ),
          if (!hasBatch && (profile == 'sustained' || profile == 'fast'))
            Text(
              tr(
                'This provider manages its own processing speed. Different goals can give the same settings.',
              ),
            )
          else
            Text(tr((choices[profile] ?? choices['balanced']!).$2)),
          if (global)
            Text(tr('These settings affect every model in this provider.')),
          if (id != null)
            Wrap(
              spacing: AppSpace.lg,
              children: [
                Text(
                  tr(
                    shared
                        ? 'Context size (total)'
                        : 'Context size per request',
                  ),
                ),
                Text('${tr('Current')}: ${window(current[id])}'),
                if (values.containsKey(id))
                  Text('${tr('Your value')}: ${window(values[id])}'),
              ],
            ),
          if (proposed is int &&
              proposed > 0 &&
              field?['verified'] == true &&
              recommended('$id')['source'] != 'default' &&
              fits) ...[
            Text(
              tr('Maximum that fits · about {0} tokens per request').replaceAll(
                '{0}',
                number(shared && slots > 1 ? proposed ~/ slots : proposed),
              ),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (trained > 0)
              Text(
                tr(
                  'Model limit · {0} tokens',
                ).replaceAll('{0}', number(trained)),
              ),
            if (slots > 1)
              Text(
                tr(
                  shared
                      ? 'The total window is divided between {0} requests.'
                      : 'Each of the {0} requests needs its own memory.',
                ).replaceAll('{0}', number(slots)),
              ),
            if (trained > proposed)
              Text(
                tr(
                  'The model supports more, but its weights and working memory also need space. A smaller model may fit more text.',
                ),
              ),
          ] else
            Text(
              tr(
                'No reliable estimate yet. Check the model details and free memory on this PC.',
              ),
            ),
          Text(
            tr(
              'A token is a piece of a word or code. Instructions, files, chat history and the reply all share the window.',
            ),
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(tr('How does this work?')),
            children: [
              Text(
                tr(
                  'For example, if 24,000 of 32,000 tokens are already in use, about 8,000 remain for the reply and new messages.',
                ),
              ),
              Text(
                tr(
                  'A bigger window remembers more. It can use more memory and slow replies. Choose a smaller window in Advanced.',
                ),
              ),
            ],
          ),
          if (writable && needsConsent) ...[
            Text(
              tr(
                'The proposed window is smaller. Confirm in Advanced or keep your current setting.',
              ),
              style: TextStyle(color: StatusColors.warnFor(context)),
            ),
            if (!_advanced)
              TextButton(
                key: const ValueKey('show-shorter'),
                onPressed: () {
                  setState(() => _advanced = true);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    final target = _confirmation.currentContext;
                    if (target != null) {
                      Scrollable.ensureVisible(target, alignment: 0.3);
                    }
                  });
                },
                child: Text(tr('Advanced')),
              ),
          ],
          if (widget.onTune != null && !batch && profile != 'quiet')
            Text(
              tr(
                'Measure and tune tests one request at a time with the GPU idle. Review the result before applying it.',
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _ask() async {
    final generation = ++_generation;
    setState(() {
      _working = true;
      _message = '';
    });
    try {
      final result = await _job(
        widget.client.modelsConfigAsk(
          key: providerKey,
          model: model,
          profile: profile,
          command: _helper!,
          focus: _focus.text,
          webSearch: _web && helper['web_search'] == true,
        ),
        generation,
      );
      if (!mounted || generation != _generation) return;
      if (result['error'] != null) {
        if (result['error'] == 'stale') {
          _staleAsk();
          return;
        }
        setState(
          () =>
              _message = tr('The helper did not return a valid configuration.'),
        );
        return;
      }
      setState(() {
        draft.remove('_approvedContext');
        draft['values'] = Map<String, dynamic>.from(result['values'] as Map);
        for (final key in [
          'config_proposal',
          'reasons',
          'summary',
          'sources',
        ]) {
          if (result.containsKey(key)) draft[key] = result[key];
        }
        _syncEditors();
      });
      _validate();
    } catch (error) {
      if (mounted && generation == _generation) {
        if (error is StateError && error.message == 'stale') {
          _staleAsk();
        } else {
          setState(
            () => _message = tr(
              'The helper did not return a valid configuration.',
            ),
          );
        }
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _working = false);
      }
    }
  }

  String get _staleMessage => providerKey == 'strata'
      ? 'The model or configuration changed. Read the settings again.'
      : 'Read the configuration again before applying.';

  void _staleAsk() {
    _draftResult = null;
    _debounce?.cancel();
    ++_validation;
    setState(() {
      _checking = false;
      _message = tr(_staleMessage);
      _check = {
        'errors': [
          {'text': _staleMessage},
        ],
      };
    });
  }

  Future<void> _apply() async {
    if (needsConsent) return;
    _draftResult = null;
    setState(() => _working = true);
    try {
      final preview = await widget.client.modelsConfigPreview(
        key: providerKey,
        model: model,
        values: Map.of(values),
        configProposal: draft['config_proposal'] as String?,
      );
      if (!mounted) return;
      if (preview['ok'] != true) {
        setState(() {
          final message = preview['error'] == 'stale'
              ? 'Read the configuration again before applying.'
              : 'Configuration could not be checked.';
          _check =
              preview['errors'] is List &&
                  (preview['errors'] as List).isNotEmpty
              ? preview
              : {
                  'errors': [
                    {'text': message},
                  ],
                };
          _message = tr(message);
        });
        return;
      }
      final applied = await widget.onApply(preview, {
        'key': providerKey,
        'model': model,
        'restart': _facts['restart'],
        'can_control': _facts['can_control'],
        'can_reload': _facts['can_reload'],
        'running': _facts['running'],
      });
      if (applied && mounted) {
        draft['values'] = <String, dynamic>{};
        _dropProposal();
        await _load(model, profile);
      }
    } catch (error) {
      if (mounted) {
        setState(() => _message = failureText(tr, error));
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _undo() async {
    final token = draft['_undo'] as String?;
    if (token == null || widget.onUndo == null) return;
    setState(() => _working = true);
    try {
      if (await widget.onUndo!(token)) {
        draft.remove('_undo');
        await _load(model, profile);
      }
    } catch (error) {
      if (mounted) setState(() => _message = failureText(tr, error));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  String display(dynamic value) =>
      value == null ? tr('Engine default') : '$value';
  String gb(dynamic value) =>
      '${((value is num ? value : 0) / (1 << 30)).toStringAsFixed(1)} GB';
  Map recommended(String id) =>
      (_facts['recommended'] as List? ?? const [])
          .cast<Map>()
          .where((r) => r['id'] == id)
          .firstOrNull ??
      const {};

  void _step(Map field, int direction) {
    final id = '${field['id']}',
        value = values.containsKey(id) ? values[id] : current[id];
    final range = field['range'] as List? ?? const [0, 10000000];
    final amount = field['type'] == 'float'
        ? 0.05
        : field['role'] == 'context'
        ? 4096
        : const {'batch', 'ubatch'}.contains(field['role'])
        ? 64
        : 1;
    final next = ((value is num ? value : range[0] as num) + direction * amount)
        .clamp(range[0] as num, range[1] as num);
    final dynamic typed = field['type'] == 'float'
        ? double.parse(next.toStringAsFixed(2))
        : next.toInt();
    _edit(id, typed);
    final controller = _editors[id];
    if (controller != null) {
      controller.value = TextEditingValue(
        text: '$typed',
        selection: TextSelection.collapsed(offset: '$typed'.length),
      );
    }
  }

  Widget _editor(Map s) {
    final id = '${s['id']}',
        value = values.containsKey(id) ? values[id] : current[id];
    final enabled = !_working && !_missingModel && s['verified'] == true;
    Widget editor;
    if (s['type'] == 'bool') {
      editor = Switch(
        key: ValueKey('config-$id'),
        value: value == true,
        onChanged: enabled ? (v) => _edit(id, v) : null,
      );
    } else if (s['type'] == 'enum') {
      final choices = s['values'] as List;
      editor = DropdownButtonFormField<Object>(
        key: ValueKey('config-$id'),
        initialValue: choices.contains(value) ? value : null,
        hint: Text(tr('Default')),
        isExpanded: true,
        items: [
          for (final c in choices)
            DropdownMenuItem(value: c, child: Text('$c')),
        ],
        onChanged: enabled ? (v) => _edit(id, v) : null,
      );
    } else {
      final special = s['special'] as List? ?? const [];
      final numeric = value is num ? value.toString() : '';
      editor = Row(
        children: [
          Expanded(
            child: TextFormField(
              key: ValueKey('config-$id'),
              controller: _editors.putIfAbsent(
                id,
                () => TextEditingController(text: numeric),
              ),
              enabled: enabled,
              keyboardType: TextInputType.numberWithOptions(
                decimal: s['type'] == 'float',
                signed: special.any((v) => v is num && v < 0),
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: special.contains(value)
                    ? '$value'
                    : value == null
                    ? tr('Default')
                    : tr('Value'),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: ValueKey('decrease-$id'),
                      tooltip: tr('Decrease'),
                      visualDensity: VisualDensity.compact,
                      onPressed: enabled ? () => _step(s, -1) : null,
                      icon: const Icon(Icons.remove, size: 16),
                    ),
                    IconButton(
                      key: ValueKey('increase-$id'),
                      tooltip: tr('Increase'),
                      visualDensity: VisualDensity.compact,
                      onPressed: enabled ? () => _step(s, 1) : null,
                      icon: const Icon(Icons.add, size: 16),
                    ),
                  ],
                ),
              ),
              onChanged: (text) {
                final parsed = s['type'] == 'float'
                    ? double.tryParse(text)
                    : int.tryParse(text);
                _edit(id, parsed ?? text);
              },
            ),
          ),
          for (final v in special)
            Padding(
              padding: const EdgeInsets.only(left: AppSpace.xs),
              child: ChoiceChip(
                key: ValueKey('special-$id-$v'),
                label: Text('$v'),
                selected: value == v,
                onSelected: enabled
                    ? (_) {
                        _edit(id, v);
                        _syncEditors();
                      }
                    : null,
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        editor,
        if (s['verified'] != true)
          Text(
            tr('Not verified on this PC'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (s['scope'] == 'default' && model != '*')
          TextButton(
            key: ValueKey('default-$id'),
            onPressed:
                enabled &&
                    (((_facts['overrides'] as List?)?.contains(id) ?? true) ||
                        values.containsKey(id))
                ? () => _useDefault(id)
                : null,
            child: Text(tr('Use the default')),
          ),
      ],
    );
  }

  Widget _row(Map s, bool wide) {
    final id = '${s['id']}',
        r = recommended(id),
        changed =
            values.containsKey(id) &&
            (values[id] == null || values[id] != current[id]);
    final reason = (draft['reasons'] as Map?)?[id] ?? r['reason'] ?? '';
    final fromAi = draft['config_proposal'] != null && values.containsKey(id);
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('${s['label']}'),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight: changed ? FontWeight.bold : null,
          ),
        ),
        if (fromAi)
          Text(
            tr('From Ask AI'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
      ],
    );
    final suggested = s['role'] == 'context' && !_hasEstimate
        ? tr('Unknown')
        : display(r['recommended']);
    final recommendation = Tooltip(
      message: tr('$reason'),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            r['source'] == 'measured'
                ? Icons.science_outlined
                : Icons.calculate_outlined,
            size: 16,
          ),
          const SizedBox(width: AppSpace.xs),
          Flexible(child: Text(suggested)),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: title),
                Expanded(flex: 2, child: Text(display(current[id]))),
                Expanded(flex: 3, child: recommendation),
                Expanded(flex: 3, child: _editor(s)),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title,
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: AppSpace.lg,
                  children: [
                    Text('${tr('Current')}: ${display(current[id])}'),
                    Text('${tr('Recommended')}: $suggested'),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
                _editor(s),
              ],
            ),
    );
  }

  Widget _fields(bool advanced) => LayoutBuilder(
    builder: (context, box) {
      final fields = schema
          .where(
            (s) =>
                (s['importance'] == 'advanced' || s['role'] == 'context') ==
                advanced,
          )
          .toList();
      final specialCount = fields.fold<int>(0, (count, field) {
        final choices = (field['special'] as List? ?? const []).length;
        return choices > count ? choices : count;
      });
      // The last column needs room for text, both step buttons and selected
      // special chips. Stack rows before that column squeezes the input away.
      final editorMinimum = 176.0 + specialCount * 80;
      final wide =
          box.maxWidth >= 640 && box.maxWidth * 3 / 11 >= editorMinimum;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wide)
            Row(
              children: [
                Expanded(flex: 3, child: Text(tr('Setting'))),
                Expanded(flex: 2, child: Text(tr('Current'))),
                Expanded(flex: 3, child: Text(tr('Recommended'))),
                Expanded(flex: 3, child: Text(tr('Your value'))),
              ],
            ),
          for (final s in fields) _row(s, wide),
        ],
      );
    },
  );
  Widget _fit() {
    final colors = Theme.of(context).colorScheme;
    final available = fit['available'] as num? ?? 0,
        total = fit['total'] as num? ?? 0;
    final color = errors.isNotEmpty
        ? colors.error
        : warnings.isNotEmpty
        ? StatusColors.warnFor(context)
        : colors.primary;
    return SectionCard(
      title: tr('Memory estimate'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_hasMemoryData && available > 0)
            LinearProgressIndicator(
              value: available > 0 ? (total / available).clamp(0, 1) : 0,
              color: color,
              minHeight: 8,
            ),
          const SizedBox(height: AppSpace.sm),
          Wrap(
            spacing: AppSpace.lg,
            runSpacing: AppSpace.sm,
            children: [
              Text(
                '${tr('Model weights')}: ${_hasMemoryData ? gb(fit['weights']) : tr('Unknown')}',
              ),
              Text(
                '${tr('KV cache')}: ${_hasMemoryData ? gb(fit['kv']) : tr('Unknown')}',
              ),
              Text('${tr('Reserve')}: ${gb(fit['reserve'])}'),
              Text(
                '${tr(fit['basis'] == 'ram' ? 'RAM available' : 'Video memory available')}: ${gb(available)}',
              ),
            ],
          ),
          for (final e in errors)
            Text(tr('${e['text']}'), style: TextStyle(color: colors.error)),
          for (final w in warnings) Text(tr('${w['text']}')),
        ],
      ),
    );
  }

  Widget _ai() {
    final enabled = !_working && !_missingModel && helpers.isNotEmpty;
    return SectionCard(
      title: tr('Ask AI'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpace.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (helpers.isNotEmpty)
                DropdownButton<String>(
                  value: _helper,
                  items: [
                    for (final h in helpers)
                      DropdownMenuItem(
                        value: '${h['command']}',
                        child: Text('${h['name']}'),
                      ),
                  ],
                  onChanged: enabled
                      ? (v) => setState(() {
                          _helper = v;
                          if (helper['web_search'] != true) _web = false;
                        })
                      : null,
                ),
              OutlinedButton.icon(
                key: const ValueKey('config-ask'),
                onPressed: enabled ? _ask : null,
                icon: const Icon(Icons.auto_awesome_outlined),
                label: Text(tr('Ask AI')),
              ),
              if (_working && !_testingDraft)
                TextButton(onPressed: _cancel, child: Text(tr('Cancel'))),
            ],
          ),
          // Who gets the question, and that it may go further: always shown.
          if (helpers.isNotEmpty && helper['name'] != null)
            Text(
              key: const ValueKey('config-forward-warning'),
              tr(
                '{0} may pass your question on to other services (for example a cloud model); Maprisma cannot check this.',
              ).replaceAll('{0}', '${helper['name']}'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          TextField(
            key: const ValueKey('config-focus'),
            controller: _focus,
            focusNode: _focusNode,
            maxLength: 500,
            enabled: !_working,
            decoration: InputDecoration(
              labelText: tr('What matters most?'),
              counterText: '',
              helperText: _partial.isEmpty ? null : _partial,
              suffixIcon: MicButton(
                appId: 'com.maprisma.Maprisma',
                tr: tr,
                controller: _focus,
                focusNode: _focusNode,
                enabled: !_working,
                onPartial: (v) {
                  if (mounted) setState(() => _partial = v);
                },
                onFinal: (text) {
                  insertDictatedText(_focus, text);
                  final cut = String.fromCharCodes(_focus.text.runes.take(500));
                  if (cut != _focus.text) {
                    _focus.value = TextEditingValue(
                      text: cut,
                      selection: TextSelection.collapsed(offset: cut.length),
                    );
                  }
                },
              ),
            ),
          ),
          if (_voice.usable)
            Text(
              '${tr('Dictation engine')} · ${_voice.engine}${const {'whisper', 'whisper.cpp', 'local'}.contains(_voice.engine) ? '' : ' · ${tr('Online dictation may use API credit.')}'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          CheckboxListTile(
            key: const ValueKey('config-web'),
            contentPadding: EdgeInsets.zero,
            title: Text(tr('Search the web for guidance')),
            value: _web,
            subtitle: Text(
              tr(
                helper['web_search'] == true
                    ? 'Uses the selected helper’s web search and may use more tokens.'
                    : 'Choose a helper with web research to use this.',
              ),
            ),
            onChanged: enabled && helper['web_search'] == true
                ? (v) => setState(() => _web = v == true)
                : null,
          ),
          if (helpers.isEmpty)
            Text(
              tr('Choose an available AI helper to ask for a configuration.'),
            ),
          if (draft['summary'] is String) Text('${draft['summary']}'),
          for (final source in draft['sources'] as List? ?? const [])
            if (source is String && smartSource(source))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () {
                    if (!openWebPage(
                      source,
                      Platform.environment['PATH'],
                      Directory.current.path,
                    )) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        SnackBar(content: Text(tr('Could not open the link.'))),
                      );
                    }
                  },
                  child: Text(source),
                ),
              ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hardware = _facts['hardware'] as Map? ?? const {};
    final strata = _strataComparison;
    final configurable = schema.any((s) => s['verified'] == true);
    final generation = _generation;
    final hasBasic = schema.any(
      (s) => s['importance'] != 'advanced' && s['role'] != 'context',
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.goBack): widget.onClose,
      },
      child: TaskReview(
        title: Text('${tr('Tune for this PC')} · ${_facts['runtime']}'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (providerKey != 'strata' &&
                widget.facts['comparison'] == true &&
                !_DraftTestCard.completedDraft(_draftResult))
              SectionCard(
                child: Text(
                  tr(
                    'The comparison tested the current settings. The proposed changes still need testing.',
                  ),
                ),
              ),
            if (widget.facts['setup'] case final Map setup)
              SetupPanel(
                setup: setup,
                tr: tr,
                compact: true,
                client: _working ? null : widget.client,
                draftFor: (name, goal) =>
                    _benchmarkDraft(name, goal, generation),
                providerKey: providerKey,
              ),
            SectionCard(
              child: Wrap(
                spacing: AppSpace.xl,
                runSpacing: AppSpace.sm,
                children: [
                  Text(
                    '${hardware['gpu'] ?? tr('CPU')} · ${gb(hardware['vram_total'])}',
                  ),
                  Text(
                    '${tr('RAM available')}: ${gb(hardware['ram_available'])}',
                  ),
                  Text(
                    '${tr('Physical cores')}: ${hardware['physical_cores'] ?? '—'}',
                  ),
                  if (providerKey == 'llamacpp' &&
                      '${_facts['build'] ?? ''}'.isNotEmpty)
                    Text(
                      '${tr('Build')}: ${const {'rocm': 'ROCm', 'vulkan': 'Vulkan', 'cuda': 'CUDA', 'cpu': 'CPU'}[_facts['build']] ?? _facts['build']}',
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            if (schema.firstOrNull?['scope'] != 'global')
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.md),
                child: DropdownButtonFormField<String>(
                  key: ValueKey('config-model-$model'),
                  initialValue: model.isEmpty ? null : model,
                  decoration: InputDecoration(labelText: tr('Model')),
                  items: [
                    for (final name
                        in _facts['scope_models'] as List? ?? const [])
                      DropdownMenuItem(
                        value: '$name',
                        child: Text(
                          name == '*' ? tr('All models (default)') : '$name',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _working || _agentBound
                      ? null
                      : (v) {
                          if (v != null) _load(v, profile, fill: true);
                        },
                ),
              ),
            const SizedBox(height: AppSpace.lg),
            if (configurable)
              _goals()
            else
              Text(
                tr(
                  'Run strata launch to choose a model, tune it and save a launch preset.',
                ),
              ),
            const SizedBox(height: AppSpace.lg),
            if (Platform.isLinux &&
                const {
                  'ollama',
                  'jan',
                  'lmstudio',
                  'koboldcpp',
                  'strata',
                  'vllm',
                }.contains(providerKey))
              _providerTest(),
            if (strata != null || _draftEligible) ...[
              _DraftTestCard(
                model: _selectedTestModel,
                ollama: _ollama,
                strata: strata,
                onTargetChanged: _working || strata == null
                    ? null
                    : (target) {
                        if (!strata.targets.contains(target)) return;
                        setState(() {
                          _strataTarget = target;
                          _draftResult = null;
                        });
                      },
                gpu: _ollama ? null : hardware['gpu'] as String?,
                tr: tr,
                ready: _draftReady,
                baselineReady: _baselineReady,
                comparing: _testingDraft && _comparingDraft,
                onTest: _canTestDraft ? _testDraft : null,
                onCompare:
                    (_canTestDraft && _baselineReady ||
                        strata != null && _canRunTest)
                    ? () => _testDraft(compare: true)
                    : null,
                onCancel: _testingDraft ? _cancel : null,
                progress: _draftProgress,
                monitor: _draftMonitor,
                result: _draftResult,
              ),
              const SizedBox(height: AppSpace.lg),
            ],
            if (!writable)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.md),
                child: Text(
                  tr(
                    '${_facts['read_only_reason'] ?? 'This provider offers configuration advice'}',
                  ),
                ),
              ),
            if (hasBasic)
              SectionCard(
                title: tr('Model configuration'),
                child: _fields(false),
              ),
            const SizedBox(height: AppSpace.lg),
            if (configurable)
              SectionCard(
                title: tr('Advanced'),
                trailing: IconButton(
                  key: const ValueKey('config-advanced'),
                  tooltip: tr('Advanced'),
                  icon: Icon(_advanced ? Icons.expand_less : Icons.expand_more),
                  onPressed: () => setState(() => _advanced = !_advanced),
                ),
                child: _advanced
                    ? Column(
                        children: [
                          if (needsConsent ||
                              draft['_approvedContext'] != null &&
                                  values[contextId] ==
                                      draft['_approvedContext'])
                            KeyedSubtree(
                              key: _confirmation,
                              child: CheckboxListTile(
                                key: const ValueKey('confirm-shorter'),
                                title: Text(tr('Allow this smaller window')),
                                value: !needsConsent,
                                onChanged: (v) => setState(() {
                                  draft['_approvedContext'] = v == true
                                      ? values[contextId]
                                      : null;
                                }),
                              ),
                            ),
                          _fields(true),
                        ],
                      )
                    : Text(tr('Threads, batches and other settings')),
              ),
            const SizedBox(height: AppSpace.lg),
            if (configurable) _fit(),
            const SizedBox(height: AppSpace.lg),
            if (!writable && (_check['snippet'] ?? _facts['snippet']) is String)
              SectionCard(
                title: tr('Configuration example'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SelectableText('${_check['snippet'] ?? _facts['snippet']}'),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton.icon(
                        key: const ValueKey('copy-config-snippet'),
                        onPressed: () => Clipboard.setData(
                          ClipboardData(
                            text: '${_check['snippet'] ?? _facts['snippet']}',
                          ),
                        ),
                        icon: const Icon(Icons.copy),
                        label: Text(tr('Copy')),
                      ),
                    ),
                  ],
                ),
              ),
            for (final note in _facts['notes'] as List? ?? const [])
              Text(tr('$note')),
            if (_working && !_testingDraft) const LinearProgressIndicator(),
            if (_message.isNotEmpty)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _working ? null : () => _load(model, profile),
                    child: Text(tr('Read again')),
                  ),
                ],
              ),
            const SizedBox(height: AppSpace.lg),
            if (configurable) _ai(),
          ],
        ),
        actions: [
          if (widget.onTune != null &&
              profile != 'several_agents' &&
              profile != 'quiet')
            TextButton(
              key: const ValueKey('tune-all'),
              onPressed: _working || _missingModel
                  ? null
                  : () => widget.onTune!(model == '*' ? null : [model]),
              child: Text(tr('Measure and tune')),
            ),
          if (configurable)
            TextButton(
              key: const ValueKey('config-reset'),
              onPressed: _working
                  ? null
                  : () {
                      setState(() {
                        _dropProposal();
                        draft['values'] = <String, dynamic>{};
                        _syncEditors();
                      });
                      _validate();
                    },
              child: Text(tr('Reset')),
            ),
          if (configurable)
            TextButton(
              key: const ValueKey('config-undo'),
              onPressed:
                  _working || draft['_undo'] == null || widget.onUndo == null
                  ? null
                  : _undo,
              child: Text(tr('Undo')),
            ),
          if (configurable)
            OutlinedButton(
              key: const ValueKey('config-recommended'),
              onPressed: _working || _missingModel || !_hasEstimate
                  ? null
                  : _recommended,
              child: Text(tr('Use recommended')),
            ),
          if (writable)
            FilledButton(
              key: const ValueKey('config-apply'),
              onPressed:
                  _working ||
                      _checking ||
                      _missingModel ||
                      errors.isNotEmpty ||
                      !changed ||
                      needsConsent
                  ? null
                  : _apply,
              child: Text(tr('Apply')),
            ),
        ],
      ),
    );
  }
}
