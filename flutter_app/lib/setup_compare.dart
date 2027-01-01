part of 'setup_view.dart';

/// Opening the chooser only discovers loaded connections. Return just the
/// verified path and goal for a separate, user-requested tuning review.
Future<Map<String, dynamic>?> compareSetups(
  BuildContext context,
  CoreClient client,
  String Function(String) tr, {
  String? initialPrompt,
}) async {
  if (!Platform.isLinux) return null;
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => _SetupCompare(client, tr, initialPrompt),
  );
}

typedef _PathId = ({String key, String agent, String model});

_PathId? _pathId(Map row) {
  final key = row['key'], agent = row['agent'], model = row['model'];
  if (key is! String ||
      agent is! String ||
      model is! String ||
      [
        key,
        agent,
        model,
      ].any((s) => s.trim().isEmpty || s.contains(RegExp(r'[\x00-\x1f]')))) {
    return null;
  }
  return (key: key, agent: agent, model: model);
}

class _SetupCompare extends StatefulWidget {
  const _SetupCompare(this.client, this.tr, this.initialPrompt);
  final String? initialPrompt;
  final CoreClient client;
  final String Function(String) tr;

  @override
  State<_SetupCompare> createState() => _SetupCompareState();
}

class _SetupCompareState extends State<_SetupCompare> {
  final _candidates = <_PathId, String?>{};
  final _selected = <_PathId>{};
  static const _choices = {..._goals, 'replay': 'Replay a task'};
  late String _goal = widget.initialPrompt == null ? 'balanced' : 'replay';
  late final _prompt = TextEditingController(text: widget.initialPrompt);
  bool get _replay => _goal == 'replay';
  String get _wireGoal => _replay ? 'balanced' : _goal;
  bool get _promptValid =>
      _prompt.text.length <= 4096 &&
      _prompt.text.trim().isNotEmpty &&
      !RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]').hasMatch(_prompt.text);
  bool get _duplicateModels =>
      {for (final id in _selected) (id.key, id.model)}.length !=
      _selected.length;
  int? _preferred;
  double? _price;
  bool _closed = false, _discovering = false, _running = false;
  bool _monitoring = false;
  String? _task, _failure;
  double? _progress;
  Timer? _timer;
  Map? _monitor;
  List<Map>? _rows;
  int? _winner;

  String tr(String s) => widget.tr(s);
  bool get _busy => _running || _discovering;
  bool get _valid =>
      _selected.length >= 2 &&
      _selected.length <= 6 &&
      (!_replay || _promptValid && !_duplicateModels);

  String _label(_PathId id) => '${id.agent} → ${id.key} → ${id.model}';
  Map<String, dynamic> _wire(_PathId id) => {
    'agent': id.agent,
    'key': id.key,
    'model': id.model,
    'revision': ?_candidates[id],
  };

  @override
  void initState() {
    super.initState();
    unawaited(_start(discover: true));
  }

  void _stop() {
    _timer?.cancel();
    final task = _task;
    _task = null;
    if (task != null) {
      unawaited(_cancelSetupTask(widget.client, task));
    }
  }

  @override
  void dispose() {
    _closed = true;
    _stop();
    _prompt.dispose();
    super.dispose();
  }

  Future<void> _start({required bool discover}) async {
    final client = widget.client;
    if (_closed || _busy || !discover && !_valid) return;
    setState(() {
      _discovering = discover;
      _running = !discover;
      _failure = _task = null;
      _progress = null;
      _monitor = null;
      _winner = null;
      _preferred = null;
      _price = null;
      _rows = null;
      if (discover) {
        _selected.clear();
        _candidates.clear();
      }
    });
    try {
      final reply = discover
          ? await client.modelsCandidates()
          : await client.modelsCompare(
              candidates: _selected.map(_wire).toList(),
              goal: _wireGoal,
              replay: _replay ? _prompt.text : null,
            );
      final task = reply['task'] as String;
      if (_closed) {
        await _cancelSetupTask(client, task);
        return;
      }
      _task = task;
      await _poll(task, 0);
    } catch (_) {
      if (!_closed) _failed();
    }
  }

  void _failed([Object? refusal]) {
    _stop();
    setState(() {
      _discovering = _running = false;
      _failure = _benchmarkRefusal(refusal);
    });
  }

  Future<void> _poll(String task, int count) async {
    try {
      final status = await widget.client.tasksStatus(task: task);
      if (_task != task) return;
      if (status['state'] == 'running') {
        final fraction = status['fraction'];
        if (fraction is num && fraction.isFinite && fraction > 0) {
          setState(() => _progress = fraction.clamp(0, 1).toDouble());
        }
        if (_running && count % 3 == 0) unawaited(_readSensors(task));
        _timer = Timer(
          const Duration(milliseconds: 400),
          () => _poll(task, count + 1),
        );
        return;
      }
      final result = status['result'];
      if (status['state'] != 'done' || result is! Map) {
        if (const {'done', 'failed', 'stopped'}.contains(status['state'])) {
          _task = null;
        }
        _failed();
        return;
      }
      if (result.containsKey('refused')) {
        _task = null;
        _failed(result['refused']);
        return;
      }
      _task = null;
      try {
        if (_discovering) {
          _discover(result['candidates'] as List);
        } else {
          _accept(result);
        }
      } catch (_) {
        _failed();
        return;
      }
      setState(() => _discovering = _running = false);
    } catch (_) {
      if (_task == task) _failed();
    }
  }

  Future<void> _readSensors(String task) async {
    if (_monitoring) return;
    _monitoring = true;
    try {
      final reading = await widget.client.modelsMonitor(key: 'comparison');
      if (_task == task && reading['current'] is Map) {
        setState(() => _monitor = {'current': reading['current']});
      }
    } catch (_) {
      // The core enforces the thermal stop even without display telemetry.
    } finally {
      _monitoring = false;
    }
  }

  void _discover(List rows) {
    final ambiguous = <_PathId>{};
    for (final row in rows.whereType<Map>()) {
      final id = _pathId(row);
      final revision = row['revision'];
      if (id == null ||
          revision != null && (revision is! String || revision.isEmpty)) {
        continue;
      }
      if (_candidates.containsKey(id) && _candidates[id] != revision) {
        ambiguous.add(id);
      }
      _candidates[id] = revision as String?;
    }
    _candidates.removeWhere((k, _) => ambiguous.contains(k));
    if (_candidates.length == 2) _selected.addAll(_candidates.keys);
  }

  void _accept(Map result) {
    final rows = (result['rows'] as List).cast<Map>();
    final remaining = {..._selected};
    if (result['goal'] != _wireGoal || rows.length != remaining.length) {
      throw const FormatException();
    }
    for (final row in rows) {
      final id = _pathId(row);
      if (id == null ||
          !remaining.remove(id) ||
          row['revision'] != _candidates[id]) {
        throw const FormatException();
      }
      if (_replay) {
        final answer = row['replay_answer'],
            ms = row['direct_ms'],
            power = row['power_w'];
        if (result.containsKey('winner') ||
            answer is! String ||
            answer.trim().isEmpty ||
            answer.length > 8192 ||
            ms is! int ||
            ms < 0 ||
            row.containsKey('truncated') && row['truncated'] is! bool ||
            power != null && (power is! num || !power.isFinite || power <= 0)) {
          throw const FormatException();
        }
      } else {
        final passed = row['passed'];
        if (passed is! int || passed < 0 || passed > 3) {
          throw const FormatException();
        }
      }
    }
    _rows = rows;
    if (_replay) return;
    final index = result['winner'];
    if (index is! int || index < 0 || index >= rows.length) return;
    final best = rows[index];
    if (best['passed'] == 3 && best['reason'] == null) {
      _winner = index;
    }
  }

  Widget _answer(Map row, int i) {
    final path = _pathId(row)!;
    final ms = row['direct_ms'] as int;
    final w = row['power_w'] as num?;
    final wh = w == null ? null : w * ms / 3600000;
    final preferred = _preferred == i;
    return SectionCard(
      title: '${path.key} · ${path.model}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.sm,
        children: [
          _metric(row, 'direct_ms', 'Direct request', ' ms'),
          Text(
            "${tr('Estimated GPU energy')} ${wh == null ? '—' : '${wh.toStringAsFixed(3)} Wh'}",
          ),
          if (wh != null && _price != null)
            Text("≈ ${(wh * _price! / 1000).toStringAsFixed(6)} USD"),
          if (row['truncated'] == true) Text(tr('Reply cut short')),
          SelectableText(row['replay_answer'] as String),
          FilterChip(
            label: Text(tr('Preferred answer')),
            selected: preferred,
            onSelected: (yes) => setState(() => _preferred = yes ? i : null),
          ),
        ],
      ),
    );
  }

  List<Widget> _answers(List<Map> rows) {
    final media = MediaQuery.of(context);
    final pair = media.size.width >= 760 && media.textScaler.scale(14) <= 18;
    return [
      if (rows.any((row) => row['power_w'] != null))
        TextField(
          key: const ValueKey('replay-price'),
          decoration: InputDecoration(
            labelText: tr('Electricity price (USD/kWh, optional)'),
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (s) {
            final n = double.tryParse(s.trim().replaceAll(',', '.'));
            setState(
              () => _price = n != null && n.isFinite && n >= 0 && n < 1000
                  ? n
                  : null,
            );
          },
        ),
      for (var i = 0; i < rows.length; i += pair ? 2 : 1)
        if (pair && i + 1 < rows.length)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _answer(rows[i], i)),
              const SizedBox(width: AppSpace.sm),
              Expanded(child: _answer(rows[i + 1], i + 1)),
            ],
          )
        else
          _answer(rows[i], i),
    ];
  }

  Widget _metric(Map row, String k, String label, String unit) {
    final n = row[k];
    return Text(
      "${tr(label)} ${n is num && n.isFinite ? '${n.round()}$unit' : '—'}",
    );
  }

  Widget _score(Map row, int i) {
    final reason = switch (row['reason']) {
      'accuracy' => 'Incorrect answer',
      'tools' => 'File test failed',
      'changed' => 'Setup changed',
      'unknown' => 'not known',
      null when row['passed'] == 3 => null,
      _ => 'Failed',
    };
    return SectionCard(
      title: _label(_pathId(row)!),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpace.xs,
        children: [
          Wrap(
            spacing: AppSpace.md,
            children: [
              if (_winner == i)
                Text(
                  tr('Best match'),
                  style: TextStyle(
                    color: StatusColors.okFor(context),
                    fontWeight: FontWeight.bold,
                  ),
                ),
              Text("${tr('Passed')} ${row['passed']}/3"),
              if (reason != null)
                Text(
                  tr(reason),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
          Wrap(
            spacing: AppSpace.lg,
            runSpacing: AppSpace.xs,
            children: [
              _metric(row, 'direct_ms', 'Direct request', ' ms'),
              _metric(row, 'agent_ms', 'Agent request', ' ms'),
              _metric(row, 'file_ms', 'File test', ' ms'),
              if (_goal == 'balanced')
                _metric(row, 'combined_ms', 'Agent request + file test', ' ms'),
              if (_goal == 'long_context' || row['context'] != null)
                _metric(row, 'context', 'Usable context', ''),
              if (_goal == 'several_agents' || row['parallel'] != null)
                _metric(row, 'parallel', 'Parallel requests', ''),
              if (_goal == 'quiet' || row['power_w'] != null)
                _metric(row, 'power_w', 'GPU power', ' W'),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    final winner = _winner;
    final explanation = switch (_goal) {
      'fast' => 'Agent request',
      'coding' => 'File test',
      'quiet' => 'This goal ranks GPU power only.',
      'long_context' => 'Usable context per request',
      'several_agents' =>
        'We compare configured slots without running simultaneous requests.',
      _ => 'Agent request + file test',
    };
    return PopScope<Map<String, dynamic>>(
      onPopInvokedWithResult: (popped, _) {
        if (popped) {
          _closed = true;
          _stop();
        }
      },
      child: AlertDialog(
        title: Text(tr('Compare setups')),
        scrollable: true,
        content: SizedBox(
          width: 620,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpace.md,
            children: [
              if (_failure case final String error)
                Text(
                  tr(error),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_busy) ...[
                LinearProgressIndicator(value: _progress),
                if (_progress case final double fraction)
                  Text('${(fraction * 100).round()}%'),
                if (_monitor case final Map current)
                  HardwareReadings(monitor: current, tr: tr),
              ],
              if (!_discovering && _candidates.length < 2 && _failure == null)
                Text(
                  tr(
                    'At least two active connections with loaded models are required.',
                  ),
                ),
              if (_candidates.length >= 2) ...[
                if (!_busy && rows == null)
                  DropdownButtonFormField<String>(
                    initialValue: _goal,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('Goal')),
                    items: [
                      for (final e in _choices.entries)
                        DropdownMenuItem(
                          value: e.key,
                          child: Text(tr(e.value)),
                        ),
                    ],
                    onChanged: (goal) {
                      if (goal != null) setState(() => _goal = goal);
                    },
                  )
                else
                  Text(
                    tr(_choices[_goal]!),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                if (!_replay) Text(tr(explanation)),
                if (_replay && rows != null)
                  ..._answers(rows)
                else if (rows != null) ...[
                  Text(
                    tr(
                      'Agent and file medians include CLI startup. Time or power differences within 5% count as a tie.',
                    ),
                  ),
                  if (winner == null)
                    Text(
                      tr('No clear winner'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  for (final (i, row) in rows.indexed) _score(row, i),
                ] else if (!_running) ...[
                  if (_replay) ...[
                    Text(
                      tr(
                        'Send only this text once to each selected local model. No agents or tools run. Servers may log requests. Remove private data first.',
                      ),
                    ),
                    TextField(
                      key: const ValueKey('replay-prompt'),
                      controller: _prompt,
                      minLines: 3,
                      maxLines: 6,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: tr('Previous task'),
                        counterText: '${_prompt.text.length}/4096',
                        errorText: !_promptValid && _prompt.text.isNotEmpty
                            ? tr('Invalid text or length')
                            : null,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    Text(
                      tr('Choose 2 to 6 distinct provider and model pairs.'),
                      style: _duplicateModels
                          ? TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            )
                          : null,
                    ),
                  ] else
                    Text(
                      tr(
                        'Choose 2 to 6 setups. Each runs three rounds in sequence using isolated test data.',
                      ),
                    ),
                  Text(
                    tr(
                      'GPU load and temperature may rise. The test stops at the temperature limit.',
                    ),
                  ),
                  for (final id in _candidates.keys)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _selected.contains(id),
                      title: Text(_label(id)),
                      onChanged:
                          !_selected.contains(id) && _selected.length >= 6
                          ? null
                          : (checked) => setState(() {
                              if (checked == true) {
                                _selected.add(id);
                              } else {
                                _selected.remove(id);
                              }
                            }),
                    ),
                ],
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr(_busy ? 'Cancel' : 'Close')),
          ),
          if (!_busy && rows == null) ...[
            TextButton(
              onPressed: () => _start(discover: true),
              child: Text(tr('Refresh')),
            ),
            if (_candidates.length >= 2)
              FilledButton(
                onPressed: _valid ? () => _start(discover: false) : null,
                child: Text(tr('Run comparison')),
              ),
          ],
          if (rows != null) ...[
            TextButton(
              onPressed: () => setState(() {
                _rows = null;
                _winner = null;
              }),
              child: Text(tr('Back')),
            ),
            if (winner != null)
              FilledButton(
                onPressed: () => Navigator.pop(context, {
                  ..._wire(_pathId(rows[winner])!),
                  'goal': _goal,
                }),
                child: Text(tr('Review in Tuning')),
              ),
          ],
        ],
      ),
    );
  }
}
