part of 'main.dart';

typedef _LiveChoice = ({String action, String id});

/// A modal view of the existing map feed. It owns no scan timer and never
/// starts an agent, checks credentials or refreshes a subscription on open.
class _LiveAgents extends StatefulWidget {
  const _LiveAgents(this.app, this.tick);
  final _MaprismaAppState app;
  final ValueNotifier<int> tick;

  @override
  State<_LiveAgents> createState() => _LiveAgentsState();
}

class _LiveAgentsState extends State<_LiveAgents> {
  _MaprismaAppState get app => widget.app;
  String tr(String key) => app.tr(key);
  final _details = <String, Future<Map<String, dynamic>?>>{};
  Set<String> _installed = const {};
  static const _companions = {
    'maprisma-playground': 'Playground',
    'maprisma-ai-monitor': 'AI Journal',
    'maprisma-llm-monitor': 'LLM Monitor',
  };

  @override
  void initState() {
    super.initState();
    if (Platform.isLinux) unawaited(_findApps());
  }

  @override
  void dispose() {
    // The route still rebuilds while it animates out after Navigator.pop.
    widget.tick.dispose();
    super.dispose();
  }

  Future<void> _findApps() async {
    try {
      final result = await app._client.desktopClients();
      final found = (result['companions'] as List? ?? const [])
          .whereType<String>();
      if (mounted) setState(() => _installed = found.toSet());
    } catch (_) {
      // Companion applications are optional.
    }
  }

  void _choose(String action, [String id = '']) {
    Navigator.pop<_LiveChoice>(context, (action: action, id: id));
  }

  Widget _button(
    String action,
    String title,
    IconData icon, [
    String id = '',
  ]) => TextButton.icon(
    key: ValueKey('live-$action-$id'),
    onPressed: () => _choose(action, id),
    icon: Icon(icon, size: 18),
    label: Text(tr(title)),
  );

  Future<Map<String, dynamic>?> _load(String command) async {
    try {
      return await app._client.agentsDetails(command: command);
    } catch (_) {
      return null;
    }
  }

  Widget _account(String command, bool ownCloud) {
    final facts = _details[command];
    if (facts == null) return const SizedBox.shrink();
    return FutureBuilder<Map<String, dynamic>?>(
      future: facts,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        final data = snapshot.data;
        if (data == null ||
            data['command'] != null && data['command'] != command) {
          return Text(tr('Could not load this item. Try again.'));
        }
        final actions = data['actions'] as Map? ?? const {};
        final plan = data['plan'] as String? ?? '';
        final providers = (data['providers'] as List? ?? const [])
            .whereType<Map>()
            .where((p) => p['active'] == true)
            .map((p) => p['name'])
            .whereType<String>();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (providers.isNotEmpty) Text(providers.join(' · ')),
            Text(
              "${tr('Subscription plan')} · ${plan.isEmpty ? tr('not known') : plan}",
            ),
            if ((app._agentBadges['agent:$command'] as Map?)?['tip']
                case final String tip)
              Text(tip),
            Wrap(
              children: [
                _button('details', 'Details', Icons.info_outline, command),
                _button('usage', 'Usage', Icons.bar_chart, command),
                if (actions['login'] == true)
                  _button('login', 'Sign in…', Icons.login, command),
                if (ownCloud)
                  _button('logout', 'Sign out', Icons.logout, command),
                if (actions['key'] == true)
                  _button('key', 'API key…', Icons.key, command),
              ],
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 680),
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.tick, ...app._terminals]),
          builder: (context, _) {
            final graph = app._graph;
            final nodes = {
              for (final n
                  in (graph?['nodes'] as List? ?? const []).whereType<Map>())
                n['id']: n,
            };
            final activity = graph?['activity'] as Map? ?? const {};
            final edges = (graph?['edges'] as List? ?? const [])
                .whereType<Map>();
            final sessions = app._terminals.where((t) => !t.ended).toList();
            final agents = app._catalog.where(
              (a) => a['installed'] == true && a['desktop_client'] == null,
            );
            final colors = Theme.of(context).colorScheme;
            final summary = ProjectTabCounts.from(app._projectSummary);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 8, 6),
                  child: Row(
                    children: [
                      Icon(Icons.monitor_heart_outlined, color: colors.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          tr('Live agents'),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Close'),
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    children: [
                      Material(
                        color: colors.secondaryContainer,
                        borderRadius: BorderRadius.circular(14),
                        child: ListTile(
                          key: const ValueKey('live-projects'),
                          leading: const Icon(Icons.dashboard_outlined),
                          title: Text(summary.describe(tr)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _choose('projects'),
                        ),
                      ),
                      for (final (i, t) in sessions.indexed)
                        ListTile(
                          key: ValueKey('live-terminal-${t.id}'),
                          title: Text(
                            '${app._terminalName(t)} · ${tr('Terminal')} ${i + 1}',
                          ),
                          subtitle: Text(
                            t.path,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          leading: const Icon(Icons.terminal),
                          onTap: () => _choose('terminal', t.id),
                        ),
                      for (final b in app._gpuBadges.values.whereType<Map>())
                        if (b['tip'] case final String tip when tip.isNotEmpty)
                          ListTile(
                            leading: const Icon(Icons.memory),
                            title: Text(tip),
                          ),
                      Padding(
                        padding: const EdgeInsets.only(top: 16, bottom: 4),
                        child: Text(
                          tr('Agents and accounts'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (agents.isEmpty)
                        _button(
                          'setup',
                          'Your first agent',
                          Icons.rocket_launch_outlined,
                        ),
                      for (final agent in agents)
                        Builder(
                          builder: (context) {
                            final command = agent['command'] as String;
                            final id = 'agent:$command';
                            final node = nodes[id];
                            final record = activity[command] as Map?;
                            final working = record?['working'] == true;
                            final running =
                                working ||
                                node?['status'] == 'running' ||
                                (record?['instances'] as num? ?? 0) > 0 ||
                                sessions.any((t) => t.command == command);
                            final ownCloud =
                                node?['own_provider'] is String &&
                                (node!['own_provider'] as String).startsWith(
                                  'cloud:',
                                ) &&
                                edges.any(
                                  (edge) =>
                                      edge['source'] == id &&
                                      edge['target'] == node['own_provider'] &&
                                      edge['kind'] == 'uses',
                                );
                            return ExpansionTile(
                              key: ValueKey('live-agent-$command'),
                              tilePadding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              childrenPadding: const EdgeInsets.fromLTRB(
                                8,
                                0,
                                8,
                                10,
                              ),
                              leading: Icon(
                                working
                                    ? Icons.bolt
                                    : running
                                    ? Icons.play_circle_outline
                                    : Icons.circle_outlined,
                                color: running
                                    ? colors.primary
                                    : colors.outline,
                              ),
                              title: Text('${agent['name']}'),
                              subtitle: Text(
                                tr(
                                  working
                                      ? 'Working'
                                      : running
                                      ? 'Running'
                                      : node == null
                                      ? 'not known'
                                      : 'Idle',
                                ),
                              ),
                              onExpansionChanged: (expanded) {
                                setState(() {
                                  if (expanded) {
                                    _details[command] = _load(command);
                                  } else {
                                    _details.remove(command);
                                  }
                                });
                              },
                              children: [_account(command, ownCloud)],
                            );
                          },
                          key: ValueKey(agent['command']),
                        ),
                      const Divider(),
                      Wrap(
                        spacing: 6,
                        children: [
                          _button(
                            'discover',
                            'Discover',
                            Icons.explore_outlined,
                          ),
                          _button('context', 'Context usage', Icons.data_usage),
                          if (Platform.isLinux)
                            _button(
                              'replay',
                              'Replay a task',
                              Icons.compare_arrows,
                            ),
                        ],
                      ),
                      if (_installed.isNotEmpty) ...[
                        Text(
                          tr('Open a companion app'),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        Wrap(
                          children: [
                            for (final entry in _companions.entries)
                              if (_installed.contains(entry.key))
                                TextButton.icon(
                                  onPressed: () =>
                                      _choose('companion', entry.key),
                                  icon: const Icon(Icons.open_in_new, size: 16),
                                  label: Text(entry.value),
                                ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
