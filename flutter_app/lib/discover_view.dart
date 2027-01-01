import 'package:material_ui/material_ui.dart';
import 'package:maprisma_core/maprisma_core.dart' show recommendedTools;

import 'connection_authoring.dart';
import 'core_client.g.dart';
import 'item_details_view.dart';
import 'mcp_catalog_view.dart';
import 'skills_web_view.dart';

part 'guided_setup.dart';

typedef DiscoverData = Map<String, dynamic>;
typedef DiscoverRequest = Future<DiscoverData> Function(String, DiscoverData);
typedef DiscoverPreview = Future<bool> Function(DiscoverData);

enum _Source { saved, found, pick, online, agent }

class _Match {
  const _Match(
    this.source,
    this.kind,
    this.row,
    this.title,
    this.about, {
    this.keywords = '',
  });
  final _Source source;
  final String kind, title, about, keywords;
  final DiscoverData row;
  bool get tool => kind == 'mcp';
  bool get connected => (row['agents'] as List? ?? []).isNotEmpty;
  String get id {
    final identity = switch (source) {
      _Source.saved => row['id'],
      _Source.found => row['program'] ?? row['path'] ?? row['where'],
      _Source.pick => row['key'],
      _Source.agent => row['command'],
      _Source.online when tool => "${row['name']}@${row['version']}",
      _Source.online => "${row['repo']}/${row['skill_id']}",
    };
    return '${source.name}/$kind/$identity';
  }
}

List<DiscoverData> _rows(dynamic value) =>
    (value as List? ?? const []).cast<DiscoverData>();

/// The only automatic reads are the cached local inventory. Registry queries,
/// package resolution and skill downloads have separate user actions.
class DiscoverView extends StatefulWidget {
  const DiscoverView({
    super.key,
    required this.data,
    required this.tr,
    required this.busy,
    required this.run,
    required this.call,
    required this.onPreview,
    required this.onAuthorPreview,
    required this.onSkillPreview,
    required this.onCatalogPreview,
    required this.onFound,
    required this.onAgent,
    this.onUndo,
    this.onSetup,
    this.editorAgents = const {},
  });

  final DiscoverData data;
  final String Function(String) tr;
  final bool busy;
  final DiscoverRequest run, call;
  final DiscoverPreview onPreview,
      onAuthorPreview,
      onSkillPreview,
      onCatalogPreview;
  final VoidCallback onFound;
  final ValueChanged<String> onAgent;
  final VoidCallback? onUndo, onSetup;
  final Set<String> editorAgents;

  @override
  State<DiscoverView> createState() => DiscoverViewState();
}

class DiscoverViewState extends State<DiscoverView> {
  final _query = TextEditingController();
  final _resultsButton = FocusNode();
  final _scroll = ScrollController();
  final _found = <String, List<DiscoverData>>{};
  final _online = <_Match>[];
  final _errors = <String>{};
  String _where = 'All', _kind = 'All', _cursor = '';
  String? _selected;
  int _generation = 0;
  bool _searching = false, _searched = false, _localError = false;
  String tr(String s) => widget.tr(s);
  List<DiscoverData> get _agents => _rows(widget.data['agents']);
  String get _term => _query.text.trim();

  @override
  void initState() {
    super.initState();
    _readLocal();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _query.dispose();
    _resultsButton.dispose();
    super.dispose();
  }

  Future<void> _readLocal() async {
    final client = CoreClient.fromCall(widget.call);
    for (final kind in ['mcp', 'skills']) {
      if (!mounted) return;
      try {
        final data = await client.foundList(kind: kind);
        if (mounted) setState(() => _found[kind] = _rows(data['items']));
      } catch (_) {
        if (mounted) setState(() => _localError = true);
      }
    }
  }

  bool backToResults() {
    if (_selected == null) return false;
    // The Results button goes away. Keep Esc on the page for the next Back.
    Focus.maybeOf(context)?.requestFocus();
    setState(() => _selected = null);
    return true;
  }

  void _edit({String? where, String? kind, bool clear = false}) {
    setState(() {
      _selected = null;
      if (clear) _query.clear();
      if (where != null) _where = where;
      if (kind != null) _kind = kind;
      if (_kind == 'agent' && (_where == 'Online' || _where == 'Connected')) {
        _where = 'All';
      }
      if (where == null && kind == null || clear) {
        _generation++;
        _online.clear();
        _errors.clear();
        _cursor = '';
        _searched = _searching = false;
        if (_where == 'Online') _where = 'All';
      }
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _search({bool more = false}) async {
    final query = _term;
    if (query.isEmpty || query.length > 100 || _searching || widget.busy) {
      return;
    }
    final generation = ++_generation;
    final cursor = more ? _cursor : '';
    setState(() {
      _selected = null;
      _searching = true;
      if (!more) {
        _online.clear();
        _cursor = '';
        _where = 'Online';
      }
      _errors.clear();
    });
    Future<void> directory(bool tool) async {
      try {
        final data = tool
            ? await widget.run('mcp.search', {'query': query, 'cursor': cursor})
            : await widget.run('skills.web_search', {'query': query});
        if (!mounted || generation != _generation) return;
        final matches = [
          for (final row in _rows(data[tool ? 'servers' : 'skills']))
            if (tool)
              _Match(
                _Source.online,
                'mcp',
                row,
                '${row['title'] ?? ''}'.isEmpty
                    ? '${row['short']}'
                    : '${row['title']}',
                '${row['description'] ?? ''}\n${row['name']}',
              )
            else
              _Match(
                _Source.online,
                'skills',
                row,
                '${row['name']}',
                "github.com/${row['repo']} · ${row['skill_id']}",
              ),
        ];
        setState(() {
          final existing = _online.map((m) => m.id).toSet();
          _online.addAll(matches.where((m) => existing.add(m.id)));
          if (tool) _cursor = data['cursor'] as String? ?? '';
        });
      } catch (_) {
        if (mounted && generation == _generation) {
          setState(() => _errors.add(tool ? 'MCP registry' : 'skills.sh'));
        }
      }
    }

    await Future.wait([directory(true), if (!more) directory(false)]);
    if (mounted && generation == _generation) {
      setState(() {
        _searching = false;
        _searched = true;
      });
    }
  }

  String _kindLabel(String kind) => tr(switch (kind) {
    'mcp' => 'MCP servers',
    'skills' => 'Skills',
    'agent' => 'Editor links · ACP',
    _ => 'All',
  });

  String _sourceLabel(_Match m) => tr(switch (m.source) {
    _Source.pick => 'Recommended',
    _Source.online => m.tool ? 'MCP registry' : 'skills.sh',
    _Source.saved when m.connected => 'Connected',
    _ => 'On this PC',
  });

  Iterable<_Match> _inventory() sync* {
    for (final kind in ['mcp', 'skills']) {
      final tool = kind == 'mcp';
      final saved = _rows(widget.data[kind]);
      for (final row in saved) {
        yield _Match(
          _Source.saved,
          kind,
          row,
          '${row['name']}',
          tool
              ? '${row['target'] ?? ''}'
              : (row['skills'] as List? ?? []).join(', '),
          keywords: '${row['agents']} ${row['id']}',
        );
      }
      for (final row in _found[kind] ?? const <DiscoverData>[]) {
        if (!tool && saved.any((s) => s['id'] == row['path'])) continue;
        yield _Match(
          _Source.found,
          kind,
          row,
          tool ? '${row['name']}' : '${row['origin']}',
          tool
              ? '${row['where']}'
              : "${row['path']} · ${(row['skills'] as List? ?? []).join(', ')}",
        );
      }
    }
    for (final p in recommendedTools) {
      final hints = p.key == 'filesystem'
          ? tr('invoices receipts bills documents folders PDFs')
          : '';
      yield _Match(
        _Source.pick,
        'mcp',
        {
          'key': p.key,
          'maker': p.maker,
          'examples': p.examples,
          'needs': p.needs,
        },
        p.title,
        tr(p.about),
        keywords:
            "${p.key} ${p.maker} ${p.about} $hints ${p.examples.map(tr).join(' ')}",
      );
    }
    if (_kind == 'agent' || _term.isNotEmpty) {
      for (final row in _agents) {
        if (!widget.editorAgents.contains("agent:${row['command']}")) continue;
        yield _Match(
          _Source.agent,
          'agent',
          row,
          '${row['name']}',
          tr('Check editor support in agent details.'),
          keywords: '${row['command']} ACP editor',
        );
      }
    }
    yield* _online;
  }

  Future<void> _quickStart() async {
    final goal = await showDialog<_GuideGoal?>(
      context: context,
      builder: (context) => _GuidedSetup(
        tr: tr,
        agents: _agents,
        hardware: CoreClient.fromCall(widget.call).modelsHardware,
        canSetUp: widget.onSetup != null,
      ),
    );
    if (!mounted || widget.busy || goal == null) return;
    if (goal == _GuideGoal.setup) {
      widget.onSetup?.call();
      return;
    }
    final pick = recommendedTools.singleWhere((p) => p.key == goal.name);
    _edit(clear: true, where: 'All', kind: 'mcp');
    _query.text = pick.title;
    setState(() => _selected = 'pick/mcp/${pick.key}');
    _resultsButton.requestFocus();
  }

  Iterable<_Match> _results() sync* {
    final goal = _goalFor(_term, tr);
    final words = _term.toLowerCase().split(RegExp(r'\s+'));
    // In recommendation text, match word prefixes (Rechnungen should
    // not find Umrechnungen). Keep substring search for saved paths and IDs.
    final prefixes = [
      for (final word in words)
        RegExp(r'(?:^|[^\p{L}\p{N}])' + RegExp.escape(word), unicode: true),
    ];
    for (final item in _inventory()) {
      if (_kind != 'All' && _kind != item.kind) continue;
      if (_where == 'Connected' && !item.connected) continue;
      if (_where == 'On this PC' &&
          (item.source == _Source.pick || item.source == _Source.online)) {
        continue;
      }
      if (_where == 'Online' && item.source != _Source.online) continue;
      if (item.source != _Source.online) {
        final haystack =
            '${item.title} ${item.about} ${item.keywords} ${_kindLabel(item.kind)}'
                .toLowerCase();
        if (item.source == _Source.pick) {
          if (goal?.name != item.row['key'] &&
              !prefixes.every((prefix) => prefix.hasMatch(haystack))) {
            continue;
          }
        } else if (!words.every(haystack.contains)) {
          continue;
        }
      }
      yield item;
    }
  }

  @override
  Widget build(BuildContext context) {
    final matches = _results().toList();
    final selected = matches.where((m) => m.id == _selected).firstOrNull;
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final wide =
            box.maxWidth >= 940 &&
            MediaQuery.textScalerOf(context).scale(14) <= 19;
        final hide = !wide && selected != null;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeFocus(
              excluding: hide,
              child: Offstage(
                offstage: hide,
                child: SizedBox(
                  width: wide ? 398 : box.maxWidth,
                  child: _list(context, matches, wide),
                ),
              ),
            ),
            if (wide) VerticalDivider(width: 1, color: colors.outlineVariant),
            if (wide || selected != null)
              Expanded(
                child: selected == null
                    ? _guide(context)
                    : Column(
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              focusNode: _resultsButton,
                              onPressed: widget.busy ? null : backToResults,
                              icon: const Icon(Icons.arrow_back),
                              label: Text(tr('Results')),
                            ),
                          ),
                          Expanded(
                            child: KeyedSubtree(
                              key: ValueKey(selected.id),
                              child: _detail(context, selected),
                            ),
                          ),
                        ],
                      ),
              ),
          ],
        );
      },
    );
  }

  Widget _guide(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 510),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('What do you want to do?'),
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 18),
              for (final (icon, label, body) in [
                (
                  Icons.handyman_outlined,
                  'MCP servers',
                  'Tools let your agent work with files, apps or services.',
                ),
                (
                  Icons.menu_book_outlined,
                  'Skills',
                  'Skills teach your agents how to do a task.',
                ),
                (
                  Icons.code,
                  'Editor links · ACP',
                  'Check editor support in agent details.',
                ),
              ])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(icon, color: theme.colorScheme.primary),
                  title: Text(tr(label)),
                  subtitle: Text(tr(body)),
                ),
              const Divider(height: 32),
              Text(
                tr(
                  'For one invoice, attach it directly. To find many invoices, try Filesystem. For a monthly summary, look for a skill.',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, List<_Match> matches, bool wide) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.all(16),
      itemCount: matches.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('discover-quick-start'),
                  onPressed: widget.busy ? null : _quickStart,
                  icon: const Icon(Icons.route_outlined),
                  label: Text(tr('Quick start')),
                ),
              ),
              const SizedBox(height: 10),
              if (!wide && _term.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    tr(
                      'Use a tool to access an app or folder. Choose a skill for reusable instructions.',
                    ),
                  ),
                ),
              TextField(
                key: const ValueKey('discover-search'),
                controller: _query,
                onChanged: (_) => _edit(),
                decoration: InputDecoration(
                  labelText: tr('What do you want to do?'),
                  hintText: tr('invoices'),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _term.isEmpty
                      ? null
                      : IconButton(
                          tooltip: tr('Clear'),
                          icon: const Icon(Icons.clear),
                          onPressed: () => _edit(clear: true),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final kind in ['All', 'mcp', 'skills', 'agent'])
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(_kindLabel(kind)),
                      selected: _kind == kind,
                      onSelected: (_) => _edit(kind: kind),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey('discover-source-$_where'),
                initialValue: _where,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: tr('Source'),
                  isDense: true,
                ),
                items: [
                  for (final s in [
                    'All',
                    'On this PC',
                    if (_kind != 'agent') ...['Connected', 'Online'],
                  ])
                    DropdownMenuItem(value: s, child: Text(tr(s))),
                ],
                onChanged: (s) => _edit(where: s),
              ),
              const SizedBox(height: 8),
              if (_kind != 'agent') ...[
                Text(
                  tr(
                    'Search online sends your words to the MCP registry and skills.sh.',
                  ),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  key: const ValueKey('discover-online'),
                  icon: const Icon(Icons.travel_explore),
                  label: Text(tr('Search online')),
                  onPressed:
                      widget.busy ||
                          _searching ||
                          _term.isEmpty ||
                          _term.length > 100
                      ? null
                      : _search,
                ),
                if (_term.length > 100) Text(tr('Use up to 100 characters.')),
              ],
              if (_searching) const LinearProgressIndicator(),
              if (_localError) Text(tr('Could not read all local items.')),
              for (final e in _errors)
                Text(
                  tr('Search failed: {0}').replaceAll('{0}', tr(e)),
                  style: TextStyle(color: colors.error),
                ),
              if (widget.onUndo != null)
                TextButton.icon(
                  icon: const Icon(Icons.undo),
                  label: Text(tr('Undo')),
                  onPressed: widget.busy ? null : widget.onUndo,
                ),
              const SizedBox(height: 10),
              if (matches.isNotEmpty)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      "${tr('Results')} · ${matches.length}",
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                ),
              if (matches.isEmpty && !_searching) ...[
                Text(
                  tr(
                    _where == 'Online' && !_searched
                        ? 'Enter a search and choose Search online.'
                        : 'No matches. Try fewer words or change the filters.',
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      _edit(where: 'All', kind: 'All', clear: true),
                  child: Text(tr('Clear')),
                ),
              ],
            ],
          );
        }
        if (index == matches.length + 1) {
          return _cursor.isNotEmpty &&
                  _kind != 'skills' &&
                  _kind != 'agent' &&
                  (_where == 'Online' || _where == 'All')
              ? TextButton(
                  onPressed: _searching || widget.busy
                      ? null
                      : () => _search(more: true),
                  child: Text(tr('More')),
                )
              : const SizedBox.shrink();
        }
        final m = matches[index - 1];
        final selected = _selected == m.id;
        final color = m.tool
            ? colors.primary
            : m.kind == 'skills'
            ? colors.tertiary
            : colors.secondary;
        return Card(
          key: ValueKey('result-${m.id}'),
          margin: const EdgeInsets.only(bottom: 8),
          clipBehavior: Clip.antiAlias,
          color: selected
              ? colors.secondaryContainer
              : colors.surfaceContainerLow,
          child: Semantics(
            selected: selected,
            button: true,
            child: InkWell(
              onTap: widget.busy
                  ? null
                  : () {
                      setState(() => _selected = m.id);
                      // Keep keyboard navigation inside the visible details.
                      _resultsButton.requestFocus();
                    },
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          m.tool
                              ? Icons.handyman_outlined
                              : m.kind == 'skills'
                              ? Icons.menu_book_outlined
                              : Icons.code,
                          size: 18,
                          color: color,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${_kindLabel(m.kind)} · ${_sourceLabel(m)}',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: color,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      m.title,
                      style: theme.textTheme.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (m.about.isNotEmpty)
                      Text(
                        m.about,
                        style: theme.textTheme.bodyMedium,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _apply(DiscoverPreview preview, DiscoverData params) async {
    if (widget.busy) return;
    if (await preview(params) && mounted) {
      setState(() {
        _selected = null;
        _found.clear();
        _localError = false;
      });
      await _readLocal();
    }
  }

  Widget _server(DiscoverData server, [DiscoverData? pick]) => McpCatalogView(
    initialServer: server,
    initialPick: pick,
    agents: _agents,
    busy: widget.busy,
    tr: tr,
    run: widget.run,
    callDirect: widget.call,
    onPreview: (params) => _apply(widget.onCatalogPreview, params),
    onClose: backToResults,
  );

  Widget _detail(BuildContext context, _Match m) {
    final row = m.row;
    if (m.source == _Source.saved) {
      return _SavedDetails(
        item: m,
        call: widget.call,
        tr: tr,
        agents: _agents,
        busy: widget.busy,
        onPreview: (p) => _apply(widget.onPreview, p),
        onClose: backToResults,
      );
    }
    final theme = Theme.of(context);
    return SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (m.source == _Source.online)
            m.tool
                ? _server(row)
                : SkillsWebView(
                    initialSkill: row,
                    busy: widget.busy,
                    tr: tr,
                    run: widget.run,
                    onPreview: (params) =>
                        _apply(widget.onSkillPreview, params),
                    onClose: backToResults,
                  )
          else if (m.source == _Source.pick)
            _Recommendation(
              item: m,
              tr: tr,
              run: widget.run,
              server: _server,
              busy: widget.busy,
            )
          else ...[
            Text(m.title, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            SelectableText(m.about),
            const SizedBox(height: 16),
            if (m.source == _Source.agent)
              FilledButton.tonal(
                onPressed: widget.busy
                    ? null
                    : () => widget.onAgent(row['command'] as String),
                child: Text(tr('Details')),
              )
            else ...[
              Text(
                tr(
                  m.tool
                      ? 'Review the program and its arguments before connecting it. Its permissions are unknown.'
                      : 'Review the skill folder before sharing it with an agent.',
                ),
              ),
              const SizedBox(height: 12),
              if (row['ready'] == false) ...[
                Text(
                  tr(
                    'This program needs unpacking first. Open Found on this PC to review it.',
                  ),
                ),
                OutlinedButton(
                  onPressed: widget.busy ? null : widget.onFound,
                  child: Text(tr('Found on this PC')),
                ),
              ] else
                ConnectionAuthoring(
                  kind: m.kind,
                  initial: row,
                  agents: _agents,
                  busy: widget.busy,
                  tr: tr,
                  onPreview: (params) => _apply(widget.onAuthorPreview, params),
                  onClose: backToResults,
                ),
            ],
          ],
        ],
      ),
    );
  }
}

class _Recommendation extends StatefulWidget {
  const _Recommendation({
    required this.item,
    required this.tr,
    required this.run,
    required this.server,
    required this.busy,
  });
  final _Match item;
  final String Function(String) tr;
  final DiscoverRequest run;
  final Widget Function(DiscoverData, DiscoverData) server;
  final bool busy;
  @override
  State<_Recommendation> createState() => _RecommendationState();
}

class _RecommendationState extends State<_Recommendation> {
  DiscoverData? _pick;
  bool _loading = false, _failed = false;
  Future<void> _resolve() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final data = await widget.run('mcp.catalog', {});
      if (!mounted) return;
      final pick = _rows(
        data['picks'],
      ).singleWhere((r) => r['key'] == widget.item.row['key']);
      if (pick['server'] is! DiscoverData) throw const FormatException();
      setState(() => _pick = pick);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pick = _pick;
    if (pick != null) {
      return widget.server(pick['server'] as DiscoverData, pick);
    }
    final m = widget.item;
    final tr = widget.tr;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${tr('Recommended')} · ${m.row['maker']}',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 6),
          Text(m.title, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 10),
          Text(m.about, style: theme.textTheme.bodyLarge),
          const SizedBox(height: 18),
          Text(tr('Example'), style: theme.textTheme.titleSmall),
          for (final example
              in (m.row['examples'] as List).cast<String>().reversed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SelectableText('“${tr(example)}”'),
            ),
          const Divider(height: 30),
          if (m.row['key'] == 'filesystem') ...[
            Text(
              tr(
                'For one file, attach it directly. For a repeatable summary, search for a skill.',
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text(tr('Needs'), style: theme.textTheme.titleSmall),
          const SizedBox(height: 6),
          Text(tr(m.row['needs'] as String)),
          const SizedBox(height: 18),
          Text(
            tr(
              'Checks versions with npm and PyPI and may refresh the MCP registry. No server starts.',
            ),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (_failed)
            Text(
              tr('Could not load this item. Try again.'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          if (_loading)
            const LinearProgressIndicator()
          else
            FilledButton.icon(
              onPressed: widget.busy ? null : _resolve,
              icon: const Icon(Icons.cloud_outlined),
              label: Text(tr('Check setup online')),
            ),
        ],
      ),
    );
  }
}

class _SavedDetails extends StatefulWidget {
  const _SavedDetails({
    required this.item,
    required this.call,
    required this.tr,
    required this.agents,
    required this.busy,
    required this.onPreview,
    required this.onClose,
  });
  final _Match item;
  final DiscoverRequest call;
  final String Function(String) tr;
  final List<DiscoverData> agents;
  final bool busy;
  final Future<void> Function(DiscoverData) onPreview;
  final VoidCallback onClose;

  @override
  State<_SavedDetails> createState() => _SavedDetailsState();
}

class _SavedDetailsState extends State<_SavedDetails> {
  late Future<DiscoverData> _details = _read();

  @override
  void didUpdateWidget(_SavedDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.item.row, oldWidget.item.row)) _details = _read();
  }

  Future<DiscoverData> _read() {
    final client = CoreClient.fromCall(widget.call);
    final id = widget.item.row['id'] as String;
    return widget.item.tool
        ? client.detailsMcp(name: id)
        : client.detailsSkills(path: id);
  }

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    final m = widget.item;
    return FutureBuilder<DiscoverData>(
      future: _details,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (!snapshot.hasData) {
          return Center(
            child: TextButton(
              onPressed: () => setState(() => _details = _read()),
              child: Text(tr('Could not load this item. Try again.')),
            ),
          );
        }
        final agents = widget.agents.where((a) => a[m.kind] == true);
        return ItemDetailsView(
          details: snapshot.requireData,
          tr: tr,
          onClose: widget.onClose,
          access: ExpansionTile(
            title: Text(tr('Manage access')),
            tilePadding: EdgeInsets.zero,
            children: [
              if (agents.isEmpty) Text(tr('No matching agents are installed.')),
              for (final agent in agents)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${agent['name']}'),
                  value: (m.row['agents'] as List).contains(agent['command']),
                  onChanged: widget.busy
                      ? null
                      : (on) => widget.onPreview({
                          'kind': m.kind,
                          'command': agent['command'],
                          'item': m.row['id'],
                          'remove': !on,
                        }),
                ),
            ],
          ),
        );
      },
    );
  }
}
