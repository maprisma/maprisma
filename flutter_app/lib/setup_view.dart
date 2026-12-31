import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'core_client.g.dart';
import 'app_look.dart';

part 'setup_benchmark.dart';
part 'setup_compare.dart';

/// The map can contain cloud, suggested, stale and project edges too.
({String agent, String key})? setupConnection(Map edge) {
  final from = edge['source'], to = edge['target'];
  if (from is! String ||
      !from.startsWith('agent:') ||
      from.length <= 6 ||
      to is! String ||
      !to.startsWith('runtime:') ||
      to.length <= 8 ||
      !const {'uses', 'available'}.contains(edge['kind'])) {
    return null;
  }
  return (agent: from.substring(6), key: to.substring(8));
}

List<String> setupProviders(Map graph, String agent) {
  final links = (graph['edges'] as List? ?? const []).whereType<Map>();
  return {
    for (final kind in ['uses', 'available'])
      for (final edge in links)
        if (edge['kind'] == kind && edge['source'] == 'agent:$agent')
          if (setupConnection(edge) case final path?) path.key,
  }.toList();
}

/// Offered only for a local provider or an agent with a local connection.
/// Reuse the normal provider chooser and the existing, reviewed settings flow.
class SetupMenu {
  const SetupMenu(this.graph, this.open);
  final Map graph;
  final void Function(String choice, {String? agent, String? key}) open;

  ValueChanged<String>? forNode(Map node) {
    final id = node['id'];
    if (node['status'] == 'missing' || id is! String) return null;
    if (node['kind'] == 'runtime' &&
        id.startsWith('runtime:') &&
        id.length > 8) {
      return (choice) => open(choice, key: id.substring(8));
    }
    if (node['kind'] == 'agent' && id.startsWith('agent:') && id.length > 6) {
      final agent = id.substring(6);
      if (setupProviders(graph, agent).isNotEmpty) {
        return (choice) => open(choice, agent: agent);
      }
    }
    return null;
  }

  static List<PopupMenuEntry<String>> entries(
    String Function(String) tr, {
    bool enabled = true,
  }) => [
    for (final (action, label, icon) in [
      ('diagnose', 'Diagnostics', Icons.monitor_heart_outlined),
      ('tune', 'Tuning', Icons.speed),
    ])
      PopupMenuItem<String>(
        value: action,
        enabled: enabled,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18),
            const SizedBox(width: AppSpace.sm),
            Flexible(child: Text(tr(label))),
          ],
        ),
      ),
  ];
}

class SetupActions extends StatelessWidget {
  const SetupActions({
    super.key,
    required this.tr,
    required this.onChoose,
    this.enabled = true,
  });
  final String Function(String) tr;
  final bool enabled;
  final ValueChanged<String> onChoose;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpace.sm,
    runSpacing: AppSpace.xs,
    children: [
      OutlinedButton.icon(
        key: const ValueKey('setup-diagnose'),
        onPressed: enabled ? () => onChoose('diagnose') : null,
        icon: const Icon(Icons.monitor_heart_outlined),
        label: Text(tr('Diagnostics')),
      ),
      FilledButton.tonalIcon(
        key: const ValueKey('setup-tune'),
        onPressed: enabled ? () => onChoose('tune') : null,
        icon: const Icon(Icons.speed),
        label: Text(tr('Tuning')),
      ),
    ],
  );
}

class SetupPanel extends StatelessWidget {
  const SetupPanel({
    super.key,
    required this.setup,
    required this.tr,
    this.compact = false,
    this.client,
    this.providerKey,
    this.draftFor,
  });
  final VoidCallback? Function(String model, String goal)? draftFor;
  final CoreClient? client;
  final String? providerKey;
  final Map setup;
  final bool compact;
  final String Function(String) tr;

  @override
  Widget build(BuildContext context) {
    final paths = (setup['paths'] as List? ?? const []).whereType<Map>();
    final shared = (setup['shared'] as List? ?? const [])
        .whereType<String>()
        .toSet();
    if (paths.isEmpty && shared.isEmpty && setup['unavailable'] != true) {
      return const SizedBox.shrink();
    }
    final text = Theme.of(context).textTheme;
    String number(dynamic n) => n is int && n > 0
        ? MaterialLocalizations.of(context).formatDecimal(n)
        : tr('not known');
    String yes(dynamic value) => value == true
        ? tr('Yes')
        : value == false
        ? tr('No')
        : tr('not known');
    Widget value(String key, String value) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr(key), style: text.bodySmall),
        Text(value, style: text.titleSmall),
      ],
    );
    return SectionCard(
      title: tr('Agent setup'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.sm,
        children: [
          if (setup['unavailable'] == true)
            Text(tr('Connection details unavailable. Refresh the map.')),
          if (shared.isNotEmpty)
            Text('${tr('Agents using this provider')} · ${shared.join(', ')}'),
          for (final path in paths) ...[
            if (!compact || setup['selectedAgent'] != null) ...[
              Text(
                [
                  path['agent'],
                  setup['provider'],
                  path['model'] == '' ? tr('not known') : path['model'],
                ].whereType<String>().join(' → '),
                style: text.titleMedium,
              ),
              if (path['active'] == false)
                Text(tr('This connection is not active.')),
              if (path['below_minimum'] == true)
                Text(
                  tr('Context below the agent minimum'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (path['available'] == false) Text(tr('Model unavailable')),
              Wrap(
                spacing: AppSpace.lg,
                runSpacing: AppSpace.xs,
                children: [
                  value('Agent context', number(path['agent_ctx'])),
                  if (path['agent_min_ctx'] is int)
                    value('Minimum context', number(path['agent_min_ctx'])),
                  value('Provider context', number(path['provider_ctx'])),
                  value('Training limit', number(path['trained_ctx'])),
                  value('Measured context', number(path['measured_ctx'])),
                  value('Usable context', number(path['usable_ctx'])),
                  if (path['limiting'] is String)
                    value(
                      'Limited by',
                      tr(switch (path['limiting']) {
                        'agent' => 'Agent',
                        'provider' => 'Provider',
                        'model' => 'Model',
                        _ => 'not known',
                      }),
                    ),
                ],
              ),
              if (!compact)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(tr('Connection details')),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: AppSpace.lg,
                        runSpacing: AppSpace.sm,
                        children: [
                          for (final entry in const {
                            'endpoint': 'Endpoint',
                            'api': 'API',
                            'reasoning': 'Reasoning',
                            'gpu_layers': 'GPU layers',
                            'parallel': 'Parallel requests',
                            'cache_k': 'Cache K',
                            'cache_v': 'Cache V',
                          }.entries)
                            value(
                              entry.value,
                              '${path[entry.key] ?? tr('not known')}',
                            ),
                          value(
                            'Timeout',
                            path['timeout_s'] is int
                                ? '${path['timeout_s']} s'
                                : tr('not known'),
                          ),
                          for (final entry in const {
                            'compatible': 'API compatibility',
                            'available': 'Model available',
                            'loaded': 'Loaded',
                            'tools': 'Tools',
                            'compression': 'Compression',
                          }.entries)
                            value(entry.value, yes(path[entry.key])),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
            if (Platform.isLinux &&
                path['benchmark'] == true &&
                client != null &&
                providerKey != null &&
                providerKey!.isNotEmpty &&
                path['agent'] is String &&
                path['agent'] != '' &&
                path['model'] is String &&
                path['model'] != '')
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.timer_outlined),
                  label: Text(
                    [
                      tr('Benchmark'),
                      if (compact && setup['selectedAgent'] == null) ...[
                        path['agent'] as String,
                        path['model'] as String,
                      ],
                    ].join(' · '),
                  ),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _SetupBenchmark(
                      client: client!,
                      draftFor: draftFor,
                      providerKey: providerKey!,
                      provider: setup['provider'] as String? ?? providerKey!,
                      agent: path['agent'] as String,
                      model: path['model'] as String,
                      tr: tr,
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class HardwareReadings extends StatelessWidget {
  const HardwareReadings({super.key, required this.monitor, required this.tr});
  final Map monitor;
  final String Function(String) tr;
  @override
  Widget build(BuildContext context) {
    final current = monitor['current'] as Map? ?? const {};
    final history = (monitor['history'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    const sensors = {
      'cpu_c': 'CPU',
      'gpu_c': 'GPU',
      'hotspot_c': 'GPU hotspot',
      'vram_c': 'Video memory temperature',
      'gpu_busy_percent': 'GPU load',
      'power_w': 'GPU power',
      'vram_used': 'Video memory',
    };
    String format(String k, num n) => k == 'vram_used'
        ? '${(n / (1 << 30)).toStringAsFixed(2)} GiB'
        : k == 'gpu_busy_percent'
        ? '${n.round()}%'
        : k == 'power_w'
        ? '${n.round()} W'
        : '${n.toStringAsFixed(1)} °C';
    String readings(Map row) => [
      for (final entry in sensors.entries)
        if (row[entry.key] case final num n)
          '${tr(entry.value)} ${format(entry.key, n)}',
    ].join('   ·   ');
    final now = readings(current);
    if (now.isEmpty && history.isEmpty) return const SizedBox.shrink();
    final peak = <String, num>{};
    for (final row in history) {
      for (final k in sensors.keys) {
        final n = row[k];
        if (n is num && (peak[k] == null || n > peak[k]!)) peak[k] = n;
      }
    }
    final state = switch (monitor['state']) {
      'thermal' => 'Stopped due to temperature',
      'interrupted' => 'Interrupted',
      'stopped' => 'Stopped',
      'failed' => 'Failed',
      'refused' => 'Refused',
      'running' => 'Running',
      'done' => 'Completed',
      _ => 'not known',
    };
    return SectionCard(
      title: tr('Hardware monitor'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.sm,
        children: [
          if (now.isNotEmpty) Text(now),
          if (history.isNotEmpty) ...[
            Text(
              [
                tr('Last measurement'),
                monitor['model'],
                tr(state),
              ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
            ),
            if (peak.isNotEmpty)
              Text('${tr('Peak readings')} · ${readings(peak)}'),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(tr('History')),
              children: [
                SizedBox(
                  height: 180,
                  child: ListView.builder(
                    primary: false,
                    itemCount: history.length,
                    itemBuilder: (context, i) {
                      final row = history[history.length - i - 1];
                      final when = DateTime.tryParse(
                        '${row['timestamp']}',
                      )?.toLocal();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '${when?.toString().split('.').first ?? '—'}   ${readings(row)}',
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
