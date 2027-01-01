import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'app_look.dart';
import 'core_client.g.dart';

/// Review cached descriptions without asking an MCP server for its tools.
class ContextReview extends StatefulWidget {
  const ContextReview({
    super.key,
    required this.client,
    required this.tr,
    required this.onInspect,
    required this.onDiscover,
  });

  final CoreClient client;
  final String Function(String) tr;
  final ValueChanged<String> onInspect;
  final VoidCallback onDiscover;

  @override
  State<ContextReview> createState() => _ContextReviewState();
}

typedef _Item = ({String kind, String id, String name});

/// Do not retain response maps (they also include configuration sections).
class _Estimate {
  _Estimate(this.item);
  final _Item item;
  final names = <String>[];
  int _bytes = 0;
  int? instructions;
  bool partial = false, missing = false;

  int? get tokens => missing ? null : (_bytes + 3) ~/ 4;

  void _name(String name) {
    names.add(name);
    _bytes += utf8.encode(name).length;
  }

  void read(Map data) {
    if (item.kind == 'mcp') {
      if (data['server'] != item.id || data['cache_status'] != 'ok') {
        missing = true;
        return;
      }
      final params = data['parameters'] as List;
      final tools = data['tools'] as List;
      partial = params.length != tools.length;
      for (final (i, tool) in tools.indexed) {
        _name(tool[0] as String);
        _bytes += utf8.encode(tool[1] as String).length;
        if (i < params.length) {
          for (final name in params[i] as List) {
            _bytes += utf8.encode(name as String).length;
          }
        }
      }
    } else {
      partial = data['partial'] == true;
      for (final member in data['members'] as List) {
        final path = member['path'] as String;
        _name(path.split(RegExp(r'[/\\]')).last);
        final description = member['description'] as String;
        if (description == '—' || description.isEmpty) {
          partial = true;
        } else {
          _bytes += utf8.encode(description).length;
        }
        final size = member['instructions'];
        if (size is int && size >= 0) {
          instructions = (instructions ?? 0) + size;
        } else {
          partial = true;
        }
        if (member['partial'] == true) partial = true;
      }
      if (names.isEmpty && partial) missing = true;
    }
  }
}

class _ContextReviewState extends State<ContextReview> {
  static const _batch = 12;
  int _generation = 0, _savedLimit = _batch;
  bool _loading = true, _failed = false, _scanning = false;
  final _agents = <String, String>{};
  final _items = <_Item, Set<String>>{};
  final _results = <_Estimate>[];
  List<_Item> _connected = [];
  String? _agent;
  String tr(String key) => widget.tr(key);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ContextReview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.client.transport != widget.client.transport) _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final previous = _agent;
    setState(() {
      _agent = null;
      _loading = true;
      _failed = _scanning = false;
      _items.clear();
      _agents.clear();
      _results.clear();
      _savedLimit = _batch;
    });
    try {
      final snapshot = await widget.client.connectionsSnapshot();
      if (!mounted || generation != _generation) return;
      for (final agent in snapshot['agents'] as List) {
        _agents[agent['command'] as String] = agent['name'] as String;
      }
      for (final kind in ['mcp', 'skills']) {
        for (final row in snapshot[kind] as List) {
          final id = row['id'] as String;
          final item = (kind: kind, id: id, name: row['name'] as String);
          _items[item] = (row['agents'] as List).cast<String>().toSet();
        }
      }
      setState(() => _loading = false);
      if (previous != null && _agents.containsKey(previous)) _choose(previous);
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _choose(String agent) {
    setState(() {
      _agent = agent;
      _connected = [
        for (final item in _items.entries)
          if (item.value.contains(agent)) item.key,
      ];
      _results.clear();
    });
    _scan();
  }

  Future<void> _scan() async {
    final generation = ++_generation;
    setState(() => _scanning = true);
    for (final item in _connected.skip(_results.length).take(_batch)) {
      var estimate = _Estimate(item);
      try {
        final data = item.kind == 'mcp'
            ? await widget.client.detailsMcp(name: item.id)
            : await widget.client.detailsSkills(path: item.id);
        estimate.read(data);
      } catch (_) {
        estimate = _Estimate(item)..missing = true;
      }
      if (!mounted || generation != _generation) return;
      setState(() => _results.add(estimate));
    }
    setState(() => _scanning = false);
  }

  String _tokens(int? n) => n == null ? tr('Unknown') : '≈ $n ${tr('tokens')}';

  Widget _summary() {
    final known = _results.where((e) => !e.missing);
    int total(String kind) => known
        .where((e) => e.item.kind == kind)
        .fold(0, (n, e) => n + e.tokens!);
    final tools = total('mcp'), skills = total('skills');
    final partial =
        known.length < _connected.length || known.any((e) => e.partial);
    final text = Theme.of(context).textTheme;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.sm,
        children: [
          Text(
            [
              _tokens(known.isEmpty ? null : tools + skills),
              if (partial) tr('Partial'),
            ].join(' · '),
            style: text.titleLarge,
          ),
          for (final (kind, label, n) in [
            ('mcp', 'MCP servers', tools),
            ('skills', 'Skills', skills),
          ])
            if (_connected.any((item) => item.kind == kind))
              Text(
                '${tr(label)} · ${_tokens(known.any((e) => e.item.kind == kind) ? n : null)}',
              ),
          Text(
            tr(
              'Estimated at 4 UTF-8 bytes per token for names, descriptions and parameter names. Skill folders may include more than this agent loads.',
            ),
            style: text.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _row(_Item item, {_Estimate? measurement, String? overlap}) {
    final id = '${item.kind}:${item.id}';
    final count = measurement?.instructions;
    return SectionCard(
      title: item.id,
      trailing: IconButton(
        key: ValueKey('context-inspect-$id'),
        tooltip: tr('Details'),
        onPressed: () => widget.onInspect(id),
        icon: const Icon(Icons.info_outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.xs,
        children: [
          Text(
            [
              tr(item.kind == 'mcp' ? 'MCP servers' : 'Skills'),
              if (measurement != null) _tokens(measurement.tokens),
              if (measurement?.partial == true) tr('Partial'),
            ].join(' · '),
          ),
          if (count != null) Text('${tr('Instruction files')} · $count B'),
          if (measurement?.missing == true)
            Text(
              tr(
                'Missing details. Check this connection before relying on the estimate.',
              ),
            ),
          if (overlap != null)
            Text(
              tr(
                'Check for overlapping names such as {0}.',
              ).replaceAll('{0}', overlap),
              style: TextStyle(color: StatusColors.warnFor(context)),
            ),
        ],
      ),
    );
  }

  Iterable<Widget> _report() sync* {
    if (_connected.isEmpty) {
      yield Text(tr('No tools or skills connected. Use Discover to find one.'));
      return;
    }
    if (_scanning) {
      yield LinearProgressIndicator(value: _results.length / _connected.length);
    }
    if (_results.isNotEmpty) yield _summary();
    if (!_scanning && _connected.length > _results.length) {
      yield TextButton(
        onPressed: _scan,
        child: Text(
          '${tr('Show more')} · ${_results.length}/${_connected.length}',
        ),
      );
    }
    final counts = <(String, String), int>{};
    for (final result in _results) {
      final item = result.item;
      for (final name in result.names) {
        counts.update((item.kind, name), (n) => n + 1, ifAbsent: () => 1);
      }
      if (item.kind == 'mcp') {
        counts.update(('server', item.name), (n) => n + 1, ifAbsent: () => 1);
      }
    }
    for (final result in _results) {
      final item = result.item;
      final overlap = item.kind == 'mcp' && counts[('server', item.name)]! > 1
          ? item.name
          : result.names
                .where((name) => counts[(item.kind, name)]! > 1)
                .firstOrNull;
      yield _row(item, measurement: result, overlap: overlap);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final saved = _items.keys.where((item) => _items[item]!.isEmpty);
    return ListView(
      padding: const EdgeInsets.all(AppSpace.lg),
      children: [
        Row(
          children: [
            Expanded(
              child: _failed
                  ? Text(tr('Connection details unavailable. Refresh the map.'))
                  : _agents.isEmpty
                  ? Text(tr('No matching agents are installed.'))
                  : DropdownButtonFormField<String>(
                      key: const ValueKey('context-agent'),
                      initialValue: _agent,
                      isExpanded: true,
                      decoration: InputDecoration(labelText: tr('Agent')),
                      items: [
                        for (final entry in _agents.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(
                              entry.value,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (agent) {
                        if (agent != null) _choose(agent);
                      },
                    ),
            ),
            IconButton(
              onPressed: _load,
              tooltip: tr('Refresh'),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (!_failed) ...[
          if (_agent == null && _agents.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.md),
              child: Text(
                tr(
                  'Choose an agent to estimate the context its tools and skills may use.',
                ),
              ),
            ),
          if (_agent != null)
            for (final row in _report())
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.md),
                child: row,
              ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              icon: const Icon(Icons.explore_outlined),
              onPressed: widget.onDiscover,
              label: Text(tr('Discover')),
            ),
          ),
          if (saved.isNotEmpty) ...[
            const Divider(),
            Text(
              tr('Saved without any agent. Review before connecting.'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final item in saved.take(_savedLimit))
              Padding(
                padding: const EdgeInsets.only(top: AppSpace.sm),
                child: _row(item),
              ),
            if (saved.length > _savedLimit)
              TextButton(
                onPressed: () => setState(() => _savedLimit += _batch),
                child: Text(tr('Show more')),
              ),
          ],
        ],
      ],
    );
  }
}
