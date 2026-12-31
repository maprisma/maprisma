part of 'setup_view.dart';

/// Opened explicitly from either Diagnostics or Tuning. Changing the goal
/// only filters the local scores already requested for this connection.
class _SetupScenarios extends StatefulWidget {
  const _SetupScenarios({
    required this.client,
    required this.providerKey,
    required this.provider,
    required this.agent,
    required this.model,
    required this.tr,
  });

  final CoreClient client;
  final String providerKey, provider, agent, model;
  final String Function(String) tr;

  @override
  State<_SetupScenarios> createState() => _SetupScenariosState();
}

class _SetupScenariosState extends State<_SetupScenarios> {
  final _notes = <String, String>{};
  final _runs = <String, List<Map>>{};
  final _editor = TextEditingController();
  String _goal = 'balanced';
  String? _task;
  bool _closed = false, _loading = true, _saving = false;
  bool _loadError = false, _saveError = false, _resetError = false;

  String tr(String s) => widget.tr(s);
  bool get _dirty => _editor.text != (_notes[_goal] ?? '');
  // The core counts Unicode code points. A single displayed character
  // can contain more than one, particularly for emoji sequences.
  int get _noteLength => _editor.text.runes.length;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  void _stop() {
    final task = _task;
    _task = null;
    if (task != null) unawaited(_cancelSetupTask(widget.client, task));
  }

  @override
  void dispose() {
    _closed = true;
    _stop();
    _editor.dispose();
    super.dispose();
  }

  void _select(String goal) {
    _goal = goal;
    _editor.text = _notes[goal] ?? '';
    _saveError = false;
    _resetError = false;
  }

  Future<void> _load() async {
    final client = widget.client;
    try {
      final handle = await client.modelsScenarios(
        agent: widget.agent,
        key: widget.providerKey,
        model: widget.model,
      );
      final task = handle['task'] as String;
      if (_closed) {
        await _cancelSetupTask(client, task);
        return;
      }
      _task = task;
      while (!_closed) {
        final status = await client.tasksStatus(task: task);
        if (_closed) return;
        if (status['state'] == 'running') {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          continue;
        }
        _task = null;
        if (status['state'] != 'done') throw const FormatException();
        final entries = status['result']['entries'] as List;
        final goals = _singleSetupGoals(widget.agent);
        String? latest;
        int latestTime = 0;
        for (final entry in entries.whereType<Map>()) {
          final goal = entry['goal'];
          if (goal is! String || !goals.containsKey(goal)) continue;
          final note = entry['note'] as String? ?? '';
          _notes[goal] = note;
          if (note.isNotEmpty) latest ??= goal;
          final runs = (entry['runs'] as List)
              .whereType<Map>()
              .take(3)
              .toList();
          _runs[goal] = runs;
          if (runs.isNotEmpty && (runs.first['at'] as int) > latestTime) {
            latestTime = runs.first['at'] as int;
            latest = goal;
          }
        }
        _select(latest ?? 'balanced');
        setState(() => _loading = false);
        return;
      }
    } catch (_) {
      if (_closed) return;
      _stop();
      _notes.clear();
      _runs.clear();
      setState(() {
        _loadError = true;
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    if (_saving || !_dirty || _noteLength > 500) return;
    final value = _editor.text.trim();
    setState(() {
      _saving = true;
      _saveError = false;
    });
    try {
      final result = await widget.client.modelsScenarioNote(
        agent: widget.agent,
        key: widget.providerKey,
        model: widget.model,
        goal: _goal,
        note: value,
      );
      if (_closed) return;
      if (result['saved'] != true) throw const FormatException();
      _notes[_goal] = value;
      _editor.text = value;
    } catch (_) {
      if (!_closed) _saveError = true;
    } finally {
      if (!_closed) setState(() => _saving = false);
    }
  }

  Future<void> _reset({Map? run}) async {
    if (_saving || _dirty) return;
    final goal = _goal;
    final selected = run == null ? _runs[goal]! : [run];
    final all = _runs.values.expand((rows) => rows).toList();
    bool allGoals = false;
    final title = tr(run == null ? 'Reset test history' : 'Delete result');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpace.md,
            children: [
              Text('${widget.agent} → ${widget.provider} → ${widget.model}'),
              if (!allGoals) Text(tr(_singleSetupGoals(widget.agent)[goal]!)),
              if (run != null) Text(_when(run['at'] as int)),
              if (run == null && all.length > selected.length)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('All goals for this setup')),
                  value: allGoals,
                  onChanged: (value) => update(() => allGoals = value == true),
                ),
              Text(
                tr(
                  'Your notes and settings will be kept. This cannot be undone.',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr(run == null ? 'Reset' : 'Delete result')),
            ),
          ],
        ),
      ),
    );
    if (_closed || confirmed != true || _dirty || _saving) return;
    setState(() {
      _saving = true;
      _resetError = false;
    });
    try {
      final ids = (allGoals ? all : selected)
          .map((r) => r['id'] as String)
          .toList();
      if (ids.isEmpty) throw const FormatException();
      final response = await widget.client.modelsScenarioDelete(
        agent: widget.agent,
        key: widget.providerKey,
        model: widget.model,
        ids: ids,
      );
      if (_closed) return;
      if (response['deleted'] != true) throw const FormatException();
      for (final rows in _runs.values) {
        rows.removeWhere((row) => ids.contains(row['id']));
      }
    } catch (_) {
      if (!_closed) _resetError = true;
    } finally {
      if (!_closed) setState(() => _saving = false);
    }
  }

  String _when(int stamp) {
    final local = MaterialLocalizations.of(context);
    if (stamp < 0 || stamp > 8640000000000000) return tr('not known');
    final at = DateTime.fromMillisecondsSinceEpoch(stamp);
    return '${local.formatShortDate(at)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(at))}';
  }

  @override
  Widget build(BuildContext context) {
    final runs = _runs[_goal] ?? const <Map>[];
    final current = runs.where((run) => run['current'] == true).firstOrNull;
    final suggestion = _suggestion(current?['result'] as Map?);
    final error = TextStyle(color: Theme.of(context).colorScheme.error);
    return PopScope<void>(
      canPop: !_saving && !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _closed = true;
          _stop();
        }
      },
      child: AlertDialog(
        scrollable: true,
        title: Text(tr('Test history and notes')),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpace.md,
            children: [
              Text(
                '${widget.agent} → ${widget.provider} → ${widget.model}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (_loading)
                const LinearProgressIndicator()
              else if (_loadError)
                Text(tr('Could not load test history.'), style: error)
              else ...[
                DropdownButtonFormField<String>(
                  initialValue: _goal,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr('Goal')),
                  items: [
                    for (final entry in _singleSetupGoals(widget.agent).entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(tr(entry.value)),
                      ),
                  ],
                  onChanged: _dirty || _saving
                      ? null
                      : (goal) {
                          if (goal != null) setState(() => _select(goal));
                        },
                ),
                if (_resetError)
                  Text(tr('Could not reset test history.'), style: error),
                if (suggestion != null)
                  SectionCard(
                    title: tr('Suggestions'),
                    child: Text(tr(suggestion)),
                  ),
                TextField(
                  controller: _editor,
                  enabled: !_saving,
                  maxLength: 500,
                  minLines: 2,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: tr('Your note for this goal'),
                    helperText: tr(
                      'Notes stay on this PC and are never sent to the model.',
                    ),
                    helperMaxLines: 3,
                    counterText: '$_noteLength/500',
                    counterStyle: _noteLength > 500 ? error : null,
                    errorText: _saveError
                        ? tr('Could not save your note.')
                        : null,
                  ),
                  onChanged: (_) => setState(() => _saveError = false),
                ),
                if (runs.isEmpty) Text(tr('No tests for this goal yet.')),
                for (final (index, run) in runs.indexed)
                  ExpansionTile(
                    key: ValueKey(run['id'] ?? (_goal, index)),
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                      tr(
                        run['current'] == true
                            ? 'Current setup'
                            : 'Earlier setup',
                      ),
                    ),
                    subtitle: Text(_when(run['at'] as int)),
                    children: [
                      _BenchmarkScores(result: run['result'] as Map, tr: tr),
                      if (run['id'] is String)
                        TextButton.icon(
                          onPressed: _dirty || _saving
                              ? null
                              : () => _reset(run: run),
                          icon: const Icon(Icons.delete_outline),
                          label: Text(tr('Delete result')),
                        ),
                    ],
                  ),
              ],
            ],
          ),
        ),
        actions: [
          if (_dirty) ...[
            TextButton(
              onPressed: _saving ? null : () => setState(() => _select(_goal)),
              child: Text(tr('Discard')),
            ),
            FilledButton(
              onPressed: _saving || _noteLength > 500 ? null : _save,
              child: Text(
                tr(_editor.text.trim().isEmpty ? 'Delete note' : 'Save note'),
              ),
            ),
          ] else ...[
            if (runs.isNotEmpty && runs.every((r) => r['id'] is String))
              TextButton(
                onPressed: _saving ? null : () => _reset(),
                child: Text(tr('Reset test history')),
              ),
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: Text(tr(_loading ? 'Cancel' : 'Close')),
            ),
            if (_loadError)
              FilledButton(
                onPressed: () {
                  setState(() {
                    _loadError = false;
                    _loading = true;
                  });
                  unawaited(_load());
                },
                child: Text(tr('Retry')),
              ),
          ],
        ],
      ),
    );
  }
}
