part of 'discover_view.dart';

enum _GuideGoal { filesystem, git, memory, setup }

// Keep literal matches (including saved paths) intact. A sentence may also
// suggest one built-in tool if an action and its object both occur as whole
// words. Ambiguous phrases fall back to the normal search. Never rewrite a
// query that will leave this device.
_GuideGoal? _goalFor(String query, String Function(String) tr) {
  if (query.isEmpty || query.length > 300) return null;
  final words = RegExp(
    r'[\p{L}\p{N}]+',
    unicode: true,
  ).allMatches(query.toLowerCase()).map((m) => m[0]!).toSet();
  if (words.length < 2) return null;
  bool has(String vocabulary) =>
      vocabulary.split(' ').any(words.contains) ||
      tr(vocabulary).toLowerCase().split(' ').any(words.contains);
  final goals = [
    if (has(
          'organize organise organizes organises sort sorts find finds read reads search searches',
        ) &&
        has(
          'files file document documents folder folders invoice invoices receipt receipts pdf pdfs',
        ))
      _GuideGoal.filesystem,
    if (has('check show review compare inspect') &&
        has('commit commits repository repositories diffs branches'))
      _GuideGoal.git,
    if (has('remember remembers recall save store') &&
        has('facts preferences details notes'))
      _GuideGoal.memory,
  ];
  return goals.length == 1 ? goals.single : null;
}

enum _DemoStep { idle, preview, connected }

/// This dialog has one read-only input. The practice connection is in-memory
/// widget state only. It has no project, filesystem or provider callbacks.
class _GuidedSetup extends StatefulWidget {
  const _GuidedSetup({
    required this.tr,
    required this.agents,
    required this.hardware,
    required this.canSetUp,
  });

  final String Function(String) tr;
  final List<DiscoverData> agents;
  final Future<DiscoverData> Function() hardware;
  final bool canSetUp;

  @override
  State<_GuidedSetup> createState() => _GuidedSetupState();
}

class _GuidedSetupState extends State<_GuidedSetup> {
  _GuideGoal _goal = _GuideGoal.filesystem;
  _DemoStep _step = _DemoStep.idle;
  bool _local = true, _paid = false;
  late final _capacity = widget.hardware();

  String tr(String s) => widget.tr(s);
  String get _tool =>
      recommendedTools.singleWhere((p) => p.key == _goal.name).title;

  void _change(VoidCallback edit) {
    setState(() {
      edit();
      _step = _DemoStep.idle;
    });
  }

  Widget _advice(BuildContext context, Map hardware) {
    final theme = Theme.of(context);
    int? reading(String key) {
      final bytes = hardware[key];
      return bytes is int && bytes >= 0 ? bytes : null;
    }

    const gib = 1 << 30;
    final ram = reading('ram_available'), vram = reading('vram_total');
    String size(int? n) =>
        n == null ? tr('Unknown') : '${(n / gib).toStringAsFixed(1)} GiB';
    final agent = widget.agents
        .where(
          (a) =>
              a['mcp'] == true &&
              (!_local || a['provider'] == true) &&
              a['name'] is String &&
              (a['name'] as String).trim().isNotEmpty,
        )
        .firstOrNull;
    final route = !_local
        ? _paid
              ? 'Use an online model with tool support. Check the price and sharing rules first.'
              : 'Check for a free plan with tool support. Review its limits and sharing rules.'
        : (vram ?? 0) >= 8 * gib
        ? 'Try a 4-bit 7B model with tool support. Check free GPU memory first.'
        : (ram ?? 0) >= 6 * gib
        ? 'Try a small 4-bit 3B model with tool support. Check memory before loading.'
        : 'Check available memory before choosing a small local model with tool support.';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            Text(
              "${tr('Recommended')} · $_tool",
              style: theme.textTheme.titleMedium,
            ),
            Text(
              tr(switch (_goal) {
                _GuideGoal.filesystem => 'Start with one read-only folder.',
                _GuideGoal.git =>
                  'Git can change the repository. Review each command.',
                _GuideGoal.memory =>
                  'Memory saves facts locally. Leave out secrets.',
                _GuideGoal.setup => throw StateError('Not a tool'),
              }),
            ),
            Text(
              agent == null
                  ? tr('Choose an agent with MCP support in Setup.')
                  : "${tr('Agent')} · ${agent['name']}",
            ),
            Text(tr(route)),
            if (_local) ...[
              Text(
                "${tr('Available')} RAM ${size(ram)} · VRAM ${size(vram)}",
                style: theme.textTheme.bodySmall,
              ),
              Text(
                tr(
                  'Check the model endpoint and tool permissions before sharing data.',
                ),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sample(BuildContext context) {
    final theme = Theme.of(context);
    final connected = _step == _DemoStep.connected;
    final color = connected
        ? theme.colorScheme.primary
        : theme.colorScheme.outline;
    final (label, action, next) = switch (_step) {
      _DemoStep.idle => ('Preview', 'preview', _DemoStep.preview),
      _DemoStep.preview => ('Connect', 'connect', _DemoStep.connected),
      _DemoStep.connected => ('Undo', 'undo', _DemoStep.idle),
    };
    return Column(
      spacing: 8,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Try a sample connection. Nothing is installed or saved.'),
          style: theme.textTheme.titleSmall,
        ),
        Row(
          children: [
            Expanded(child: Text(_tool, textAlign: TextAlign.center)),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: Divider(color: color, thickness: 2)),
                  Icon(connected ? Icons.link : Icons.link_off, color: color),
                  Expanded(child: Divider(color: color, thickness: 2)),
                ],
              ),
            ),
            Expanded(
              child: Text(tr('Example agent'), textAlign: TextAlign.center),
            ),
          ],
        ),
        if (_step != _DemoStep.idle)
          Semantics(
            liveRegion: true,
            child: Text(
              connected
                  ? "${tr('Connected')} · $_tool"
                  : tr(
                      'The example agent will be able to use {0}.',
                    ).replaceAll('{0}', _tool),
              textAlign: TextAlign.center,
            ),
          ),
        OutlinedButton(
          key: ValueKey('guide-demo-$action'),
          onPressed: () => setState(() => _step = next),
          child: Text(tr(label)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.all(12),
      scrollable: true,
      title: Text(tr('Quick start')),
      content: SizedBox(
        width: 540,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(tr('What do you want to do?')),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (goal, label) in const [
                  (_GuideGoal.filesystem, 'Organize my documents'),
                  (_GuideGoal.git, 'Review commits'),
                  (_GuideGoal.memory, 'Remember my preferences'),
                ])
                  ChoiceChip(
                    key: ValueKey('guide-${goal.name}'),
                    label: Text(tr(label)),
                    selected: _goal == goal,
                    onSelected: (_) => _change(() => _goal = goal),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilterChip(
                  key: const ValueKey('guide-local'),
                  label: Text(tr('Prefer a local model')),
                  selected: _local,
                  onSelected: (v) => _change(() {
                    _local = v;
                    _paid = false;
                  }),
                ),
                FilterChip(
                  key: const ValueKey('guide-paid'),
                  label: Text(tr('Consider paid plans')),
                  selected: _paid,
                  onSelected: _local ? null : (v) => _change(() => _paid = v),
                ),
              ],
            ),
            FutureBuilder<DiscoverData>(
              future: _capacity,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const LinearProgressIndicator();
                }
                final hardware = snapshot.data?['hardware'];
                return _advice(context, hardware is Map ? hardware : const {});
              },
            ),
            _sample(context),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Close')),
        ),
        if (widget.canSetUp)
          TextButton(
            key: const ValueKey('guide-setup'),
            onPressed: () => Navigator.pop(context, _GuideGoal.setup),
            child: Text(tr('Setup')),
          ),
        FilledButton(
          key: const ValueKey('guide-search'),
          onPressed: () => Navigator.pop(context, _goal),
          child: Text("${tr('Discover')} · $_tool"),
        ),
      ],
    );
  }
}
