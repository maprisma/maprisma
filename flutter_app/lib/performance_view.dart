import 'app_look.dart';
import 'core_client.g.dart';
import 'provider_config_view.dart';
import 'package:flutter/material.dart';
import 'task_card.dart';

const _buildNames = {
  'rocm': 'ROCm',
  'vulkan': 'Vulkan',
  'cuda': 'CUDA',
  'cpu': 'CPU',
};

String _gb(dynamic n) => '${((n as num) / (1 << 30)).toStringAsFixed(1)} GB';

/// short_number: 32768 → 32k.
String shortNumber(dynamic n) =>
    n is int && n != 0 && n % 1024 == 0 ? '${n ~/ 1024}k' : '$n';

/// The choices of a tuning key whose allowed values are a plain list
/// ("on|off|auto"); null when they are a pattern (numbers).
List<String>? _choices(String regex) {
  final parts = regex.split('|');
  return parts.every((x) => RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(x))
      ? parts
      : null;
}

/// A local LLM's performance (models.tuning, the GTK Performance card): its
/// build, the GPU stacks, the video memory, each model's context against what
/// the card holds, and its settings for every model. A change goes through
/// the connection preview: onChange(section, setting, value).
class PerformanceView extends StatefulWidget {
  const PerformanceView({
    super.key,
    required this.facts,
    required this.tr,
    required this.onChange,
    required this.onClose,
    this.onAsk,
    this.answer,
    this.onTune,
    this.client,
    this.draft,
    this.onApply,
    this.onUndo,
  });
  final CoreClient? client;
  final Map<String, dynamic>? draft;
  final Future<bool> Function(Map<String, dynamic>, Map<String, dynamic>)?
  onApply;
  final Future<bool> Function(String)? onUndo;
  final Map<String, dynamic> facts;
  final String Function(String) tr;
  final void Function(String section, String setting, String value) onChange;
  final VoidCallback onClose;

  /// Tips from an agent for AI checks (models.tuning_ask): its checked answer.
  final Future<Map<String, dynamic>> Function(String command)? onAsk;

  /// The last answer for this local LLM, kept while the app runs.
  final Map<String, dynamic>? answer;

  /// Measure and tune (models.tune, llama.cpp): the models named, or all
  /// (null), measured on this card with the build the service runs.
  final void Function(List<String>? models)? onTune;

  @override
  State<PerformanceView> createState() => _PerformanceViewState();
}

class _PerformanceViewState extends State<PerformanceView> {
  Map<String, dynamic>? _answer;
  String? _asking, _helper;
  bool _failed = false;

  Map<String, dynamic> get facts => widget.facts;
  String tr(String key) => widget.tr(key);
  void onChange(String section, String setting, String value) =>
      widget.onChange(section, setting, value);

  @override
  void initState() {
    super.initState();
    _answer = widget.answer;
    final helpers = (facts['helpers'] as List? ?? const []).cast<Map>();
    if (helpers.isNotEmpty) _helper = '${helpers.first['command']}';
  }

  Future<void> _ask(String command, String name) async {
    setState(() {
      _asking = name;
      _failed = false;
    });
    try {
      final answer = await widget.onAsk!(command);
      if (mounted) setState(() => _answer = answer);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _asking = null);
    }
  }

  List<Widget> _tips(BuildContext context) {
    final helpers = (facts['helpers'] as List? ?? const []).cast<Map>();
    if (widget.onAsk == null || helpers.isEmpty) return const [];
    final text = Theme.of(context).textTheme;
    final helper =
        helpers.where((h) => h['command'] == _helper).firstOrNull ??
        helpers.first;
    final answer = _answer;
    final suggestions = (answer?['suggestions'] as List? ?? const [])
        .cast<Map>();
    return [
      const SizedBox(height: 12),
      Text(tr('Tips from an agent'), style: text.titleMedium),
      Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (helpers.length > 1)
            DropdownButton<String>(
              value: '${helper['command']}',
              items: [
                for (final h in helpers)
                  DropdownMenuItem(
                    value: '${h['command']}',
                    child: Text('${h['name']}'),
                  ),
              ],
              onChanged: _asking != null
                  ? null
                  : (v) => setState(() => _helper = v),
            ),
          FilledButton(
            key: const ValueKey('tuning-ask'),
            onPressed: _asking != null
                ? null
                : () => _ask('${helper['command']}', '${helper['name']}'),
            child: Text(tr('Ask {0}').replaceAll('{0}', '${helper['name']}')),
          ),
        ],
      ),
      Text(
        tr(
          'It sees the facts above (names and numbers only); you choose what to apply.',
        ),
      ),
      // Who gets the facts, and that they may go further: always shown.
      Text(
        key: const ValueKey('tuning-forward-warning'),
        tr(
          '{0} may pass your question on to other services (for example a cloud model); Maprisma cannot check this.',
        ).replaceAll('{0}', '${helper['name']}'),
      ),
      if (_asking != null) ...[
        Text(
          tr("{0} looks at {1}'s settings")
              .replaceAll('{0}', _asking!)
              .replaceAll('{1}', '${facts['runtime']}'),
        ),
        const LinearProgressIndicator(),
      ],
      if (_failed)
        Text(
          tr('Search failed: {0}').replaceAll('{0}', '').trim(),
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      if (answer != null && _asking == null) ...[
        if ('${answer['summary'] ?? ''}'.isNotEmpty)
          Text('${answer['summary']}'),
        if (suggestions.isEmpty) Text(tr('No change suggested.')),
        for (final item in suggestions)
          ListTile(
            key: ValueKey(
              'tip-${item['kind']}-${item['model']}-${item['key']}',
            ),
            title: Text('${item['title']}'),
            subtitle: Text(
              [
                switch (item['kind']) {
                  'setting' =>
                    '${item['key']} = ${item['value']}${item['model'] == '*' ? '' : ' · ${item['model']}'}',
                  'context' =>
                    tr('context {0} · {1}')
                        .replaceAll('{0}', '${item['value']}')
                        .replaceAll('{1}', '${item['model']}'),
                  'build' => tr('the {0} build').replaceAll(
                    '{0}',
                    _buildNames[item['value']] ?? '${item['value']}',
                  ),
                  _ => '',
                },
                '${item['why']}',
                if (item['kind'] == 'build')
                  tr(
                    "Install it from the local LLM's menu on the map (Update…), then compare.",
                  ),
              ].where((l) => l.isNotEmpty).join('\n'),
            ),
            trailing:
                (item['kind'] == 'setting' ||
                    (item['kind'] == 'context' && facts['key'] == 'llamacpp'))
                ? TextButton(
                    onPressed: () => onChange(
                      '${item['model']}',
                      '${item['key']}',
                      '${item['value']}',
                    ),
                    child: Text(tr('Apply')),
                  )
                : null,
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (widget.client != null && facts['schema'] is List) {
      return ProviderConfigurationView(
        facts: facts,
        client: widget.client!,
        draft: widget.draft!,
        tr: tr,
        onClose: widget.onClose,
        onApply: widget.onApply!,
        onUndo: widget.onUndo,
        onTune: widget.onTune,
      );
    }
    final text = Theme.of(context).textTheme;
    final build = '${facts['build'] ?? ''}';
    final tuning = (facts['tuning'] as Map? ?? const {}).cast<String, List>();
    final shared =
        ((facts['settings'] as Map? ?? const {})['*'] as Map? ?? const {})
            .cast<String, dynamic>();
    // Only llama.cpp keeps a model's context in a file the app changes.
    final contextSettable = facts['key'] == 'llamacpp';
    Widget tile(String title, String value, String detail) => Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: text.labelMedium),
              Text(value, style: text.titleMedium),
              if (detail.isNotEmpty)
                Text(detail, maxLines: 3, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
    return TaskReview(
      title: Text(
        '${tr('Performance')} · ${facts['runtime']}',
        style: text.titleLarge,
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              tile(
                tr('Build'),
                build.isEmpty ? tr('not known') : _buildNames[build] ?? build,
                '${facts['devices'] ?? ''}',
              ),
              tile(
                tr('GPU stacks'),
                (facts['stacks'] as List).isEmpty
                    ? tr('none found')
                    : (facts['stacks'] as List).join(', '),
                '',
              ),
              tile(tr('Video memory'), _gb(facts['vram']), '${facts['gpu']}'),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(tr('Context per model'), style: text.titleMedium),
              ),
              if (widget.onTune != null && contextSettable)
                FilledButton.tonal(
                  key: const ValueKey('tune-all'),
                  onPressed: () => widget.onTune!(null),
                  child: Text(tr('Measure and tune')),
                ),
            ],
          ),
          for (final model in (facts['models'] as List).cast<Map>())
            () {
              final untuned = (facts['untuned'] as List? ?? const []).contains(
                model['name'],
              );
              final best = model['best'] as int, now = model['context'] as int;
              final over = best != 0 && now > best;
              final room = best != 0 && now != 0 && best > now;
              final line = [
                if (model['size'] != 0) _gb(model['size']),
                now != 0
                    ? tr('now {0}').replaceAll('{0}', shortNumber(now))
                    : tr('its default'),
                if (best != 0)
                  tr('fits {0}').replaceAll('{0}', shortNumber(best)),
                if (model['trained'] != 0)
                  tr(
                    'trained for {0}',
                  ).replaceAll('{0}', shortNumber(model['trained'])),
                if (untuned && contextSettable)
                  tr('Not measured for this build yet'),
              ].join(' · ');
              return ListTile(
                key: ValueKey('context-${model['name']}'),
                leading: over || room
                    ? Tooltip(
                        message: tr(
                          over
                              ? 'More than the card holds: it would not load, or spill into RAM'
                              : 'The card holds more',
                        ),
                        child: Icon(
                          over ? Icons.warning_amber : Icons.arrow_upward,
                          color: over
                              ? Theme.of(context).colorScheme.error
                              : null,
                        ),
                      )
                    : null,
                title: Text('${model['name']}'),
                subtitle: Tooltip(
                  message: model['per_token'] == 0
                      ? ''
                      : tr(
                          '{0} KB of video memory per token of context',
                        ).replaceAll(
                          '{0}',
                          '${(model['per_token'] as int) ~/ 1024}',
                        ),
                  child: Text(line),
                ),
                trailing:
                    contextSettable && (over || room || widget.onTune != null)
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (over || room)
                            TextButton(
                              onPressed: () => onChange(
                                '${model['name']}',
                                'ctx-size',
                                '$best',
                              ),
                              child: Text(
                                tr(
                                  'Set to {0}',
                                ).replaceAll('{0}', shortNumber(best)),
                              ),
                            ),
                          if (widget.onTune != null)
                            TextButton(
                              key: ValueKey('tune-${model['name']}'),
                              onPressed: () =>
                                  widget.onTune!(['${model['name']}']),
                              child: Text(tr('Measure and tune')),
                            ),
                        ],
                      )
                    : null,
              );
            }(),
          if (tuning.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(tr('Settings for every model'), style: text.titleMedium),
            for (final e in tuning.entries)
              () {
                final choices = _choices(e.value[0] as String);
                final current = shared[e.key] as String?;
                return ListTile(
                  key: ValueKey('tuning-${e.key}'),
                  title: Text(e.key),
                  subtitle: Text('${e.value[1]}'),
                  trailing: choices == null
                      ? Text(current ?? '—')
                      : DropdownButton<String>(
                          value: choices.contains(current) ? current : null,
                          hint: const Text('—'),
                          items: [
                            for (final c in choices)
                              DropdownMenuItem(value: c, child: Text(c)),
                          ],
                          onChanged: (v) {
                            if (v != null && v != current) {
                              onChange('*', e.key, v);
                            }
                          },
                        ),
                );
              }(),
          ],
          ..._tips(context),
        ],
      ),
      actions: const [], // Back in the window's header leads out
    );
  }
}

/// A snapshot of one provider. Benchmarks only run on explicit request.
/// The owner runs the existing measurement, review and apply flow.
class ProviderDiagnosticsView extends StatefulWidget {
  const ProviderDiagnosticsView({
    super.key,
    required this.facts,
    required this.tr,
    this.onTune,
    this.onRefresh,
    this.onSelected,
    this.onConfigure,
  });

  final Map<String, dynamic> facts;
  final String Function(String) tr;
  final void Function(List<String>? models)? onTune;
  final VoidCallback? onRefresh;
  final ValueChanged<String>? onSelected;
  final VoidCallback? onConfigure;

  @override
  State<ProviderDiagnosticsView> createState() =>
      _ProviderDiagnosticsViewState();
}

class _ProviderDiagnosticsViewState extends State<ProviderDiagnosticsView> {
  String? _selected;

  @override
  void didUpdateWidget(ProviderDiagnosticsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.facts['key'] != oldWidget.facts['key']) _selected = null;
  }

  static Map<String, Map> _byName(dynamic rows) => {
    for (final row in (rows as List? ?? const []).whereType<Map>())
      if (row['name'] is String && row['name'] != '')
        row['name'] as String: row,
  };

  static String _memory(num bytes) =>
      '${(bytes / (1 << 30)).toStringAsFixed(1)} GiB';

  @override
  Widget build(BuildContext context) {
    final facts = widget.facts;
    final tr = widget.tr;
    final text = Theme.of(context).textTheme;
    final provider = facts['provider'] as Map? ?? const {};
    final key = facts['key'] ?? provider['key'];
    final installed = provider['installed'] != false;
    final status = !installed
        ? 'Not installed'
        : provider['server_off'] == true
        ? 'Off'
        : provider['running'] == true
        ? 'Running'
        : provider['running'] == false
        ? 'Stopped'
        : 'not known';
    final gpu = facts['gpu'] ?? '';
    final vram = facts['vram'] as num? ?? 0;
    final providerVram = facts['providerVram'] as num? ?? 0;
    final loaded = (facts['loaded'] as List? ?? const []).whereType<String>();
    final build = facts['build'] ?? '';
    final details = _byName(facts['models']);
    // The core may limit detailed context estimates to part of the library.
    final names = {
      ...details.keys,
      ...(provider['models'] as List? ?? const []).whereType<String>().where(
        (s) => s.isNotEmpty,
      ),
    };
    final measured = _byName(facts['measurements']);
    final selected = _selected ?? facts['selectedModel'] as String?;
    final model = names.contains(selected)
        ? selected
        : names.where(measured.containsKey).firstOrNull ?? names.firstOrNull;
    final info = details[model];
    final size = info?['size'] as num? ?? 0;
    final current = info?['context'] as int? ?? 0;
    final best = info?['best'] as int? ?? 0;
    final trained = info?['trained'] as int? ?? 0;
    final canTune = key == 'llamacpp' && widget.onTune != null;
    final result = measured[model];
    final measuredBuild = facts['measuredBuild'] ?? '';
    final stale = measuredBuild != '' && measuredBuild != build;
    final when = DateTime.tryParse(
      '${result?['date'] ?? facts['measuredAt']}',
    )?.toLocal();
    final skipped = _byName(facts['skipped'])[model]?['reason'];
    final local = MaterialLocalizations.of(context);

    Widget group(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpace.sm,
      children: children,
    );
    Widget actions(List<Widget> children) => Wrap(
      spacing: AppSpace.sm,
      runSpacing: AppSpace.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
    Widget metric(String label, String value) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: text.bodySmall),
        Text(value, style: text.titleMedium),
      ],
    );
    return group([
      SectionCard(
        child: group([
          actions([
            Icon(
              status == 'Running'
                  ? Icons.check_circle_outline
                  : Icons.info_outline,
              color: status == 'Running' ? StatusColors.okFor(context) : null,
            ),
            Text(tr(status), style: text.titleMedium),
            if (provider['address'] case final String address
                when address.isNotEmpty)
              Text(address),
            if (widget.onRefresh != null)
              IconButton(
                tooltip: tr('Refresh'),
                onPressed: widget.onRefresh,
                icon: const Icon(Icons.refresh),
              ),
            if (widget.onConfigure != null)
              OutlinedButton(
                onPressed: widget.onConfigure,
                child: Text(tr('Settings')),
              ),
          ]),
          if (installed)
            Wrap(
              spacing: AppSpace.xl,
              runSpacing: AppSpace.sm,
              children: [
                if (build != '')
                  metric(tr('Build'), _buildNames[build] ?? build),
                if (gpu != '') metric('GPU', gpu),
                metric(
                  tr('Video memory'),
                  vram > 0 ? _memory(vram) : tr('not known'),
                ),
                if (providerVram > 0)
                  metric(tr('Used by this provider'), _memory(providerVram)),
                metric(tr('Models'), '${names.length}'),
              ],
            ),
        ]),
      ),
      if (installed && loaded.isNotEmpty)
        Text('${tr('Loaded models')} · ${loaded.join(', ')}'),
      if (installed &&
          key == 'strata' &&
          Theme.of(context).platform == TargetPlatform.linux)
        SelectableText(
          tr(
            'Run strata launch to choose a model, tune it and save a launch preset.',
          ),
        )
      else if (installed && model == null)
        Text(tr('Add a local model to check its performance.')),
      if (installed && model != null) ...[
        SectionCard(
          title: tr('Model'),
          child: group([
            if (names.length > 1)
              DropdownButton<String>(
                isExpanded: true,
                value: model,
                itemHeight: null,
                items: [
                  for (final name in names)
                    DropdownMenuItem(value: name, child: Text(name)),
                ],
                onChanged: (name) {
                  if (name == null) return;
                  setState(() => _selected = name);
                  widget.onSelected?.call(name);
                },
              )
            else
              Text(model, style: text.titleMedium),
            if (info != null)
              Text(
                [
                  if (size > 0) _memory(size),
                  '${tr('Context size')} · ${current > 0 ? shortNumber(current) : tr('its default')}',
                  if (best > 0)
                    tr(
                      'Estimated GPU fit: {0} tokens',
                    ).replaceAll('{0}', shortNumber(best)),
                  if (trained > 0)
                    tr(
                      'trained for {0}',
                    ).replaceAll('{0}', shortNumber(trained)),
                ].join('   ·   '),
              ),
            if (best > 0 && current > best)
              Text(
                tr(
                  'More than the card holds: it would not load, or spill into RAM',
                ),
                style: TextStyle(color: StatusColors.warnFor(context)),
              ),
            if (info != null || key == 'ollama')
              Text(
                tr(
                  'A shorter context uses less memory but keeps less conversation history.',
                ),
              ),
            if (key == 'ollama')
              SelectableText(
                tr(
                  'Run ollama ps to check how a loaded model is split between CPU and GPU.',
                ),
              ),
          ]),
        ),
        SectionCard(
          title: tr('Tokens per second'),
          child: group([
            if (!canTune)
              Text(
                tr(
                  'Automatic speed tests are unavailable for this provider on this system.',
                ),
              )
            else ...[
              if (facts['refused'] case final String reason
                  when reason.isNotEmpty)
                Text(tr(reason)),
              if (skipped is String && skipped.isNotEmpty)
                Text(tr('Not measured: {0}').replaceAll('{0}', tr(skipped))),
              if (result != null && stale)
                Text(tr('The build changed. Run the test again.'))
              else if (result != null) ...[
                Wrap(
                  spacing: AppSpace.xl,
                  runSpacing: AppSpace.sm,
                  children: [
                    metric(tr('Reading your prompt'), '${result['pp'] ?? '—'}'),
                    metric(tr('Writing the answer'), '${result['tg'] ?? '—'}'),
                  ],
                ),
                Text(
                  [
                    tr('Last test'),
                    if (result['ctx'] is int)
                      "${tr('Context size')} ${result['ctx']}",
                    if (result['ubatch'] is int) "ubatch ${result['ubatch']}",
                    if (when != null) local.formatShortDate(when),
                    if (when != null)
                      local.formatTimeOfDay(TimeOfDay.fromDateTime(when)),
                    if (measuredBuild != '')
                      _buildNames[measuredBuild] ?? measuredBuild,
                  ].join(' · '),
                  style: text.bodySmall,
                ),
              ],
              Text(
                tr(
                  'With the GPU idle, test how fast the model reads and replies. Review suggested settings before applying them.',
                ),
              ),
              actions([
                FilledButton(
                  onPressed: () => widget.onTune!([model]),
                  child: Text(tr('Measure and tune')),
                ),
                if (names.length > 1)
                  OutlinedButton(
                    onPressed: () => widget.onTune!(null),
                    child: Text(tr('Test all models')),
                  ),
              ]),
            ],
          ]),
        ),
      ],
    ]);
  }
}
