part of 'setup_view.dart';

const _goals = {
  'balanced': 'Everyday use',
  'fast': 'Quick replies',
  'long_context': 'Large documents',
  'coding': 'Coding',
  'several_agents': 'Multiple agents',
  'quiet': 'Cool and quiet',
};

Map<String, String> _singleSetupGoals(String agent) => {
  ..._goals,
  if (const {'pi', 'omp', 'hermes', 'openclaw'}.contains(agent))
    'session': 'Follow-up replies',
};

const _advice = {
  'accuracy': 'Check answer accuracy before tuning speed.',
  'tools': 'Check the agent’s file tools and permissions.',
  'agent': 'Review the agent’s instructions and tools.',
  'provider': 'Tune the provider for quicker replies.',
  'context': 'Check the agent and provider context limits.',
  'parallel': 'Check the context available per parallel request.',
  'cool': 'Let the PC cool down before longer runs.',
  'keep': 'Keep the current settings.',
  'incomplete': 'Some checks did not finish. Retry with an idle provider.',
};

String? _suggestion(Map? result) {
  final advice = result?['advice'];
  if (result?['goal'] == 'session' &&
      advice == 'keep' &&
      result?['turns'] is List) {
    final turns = result!['turns'] as List;
    if (turns.length == 3 &&
        turns.every(
          (r) =>
              r is Map &&
              r['correct'] == true &&
              r['error'] != true &&
              r['ms'] is int &&
              r['ms'] > 0,
        ) &&
        turns.skip(1).every((r) => r['ms'] < turns.first['ms'])) {
      return 'Both follow-ups were faster in this test. Keep the session open for related questions.';
    }
  }
  return _advice[advice];
}

const _thermal =
    'Temperature limit reached. Let the PC cool down before retrying.';

String _benchmarkRefusal(Object? reason) => switch (reason) {
  'no_reply' =>
    'The agent finished without a visible reply. Try a different model.',
  'unavailable' => 'Check the active connection and load the selected model.',
  'sensors' => 'Temperature readings are unavailable. The test cannot start.',
  'busy' => 'The provider is busy. Try again when it is idle.',
  'Another measurement is running' => 'Another measurement is running',
  'thermal' || _thermal => _thermal,
  _ => 'Could not verify a local result',
};

// The dialog owns the task, including the gap between Run and the first
// reply. A late task handle must still be cancelled after dismissal.
Future<void> _cancelSetupTask(CoreClient client, String task) async {
  try {
    await client.tasksCancel(task: task);
  } catch (_) {
    // The core may have already ended the task or disconnected.
  }
}

class _SetupBenchmark extends StatefulWidget {
  const _SetupBenchmark({
    required this.client,
    required this.draftFor,
    required this.providerKey,
    required this.provider,
    required this.agent,
    required this.model,
    required this.tr,
  });

  final CoreClient client;
  final VoidCallback? Function(String model, String goal)? draftFor;
  final String providerKey, provider, agent, model;
  final String Function(String) tr;

  @override
  State<_SetupBenchmark> createState() => _SetupBenchmarkState();
}

class _SetupBenchmarkState extends State<_SetupBenchmark> {
  String _goal = 'balanced';
  String? _task;
  bool _running = false, _closed = false;
  Map? _result, _readings;
  Timer? _timer;
  String tr(String s) => widget.tr(s);

  void _stop() {
    _timer?.cancel();
    final task = _task;
    _task = null;
    if (task != null) unawaited(_cancelSetupTask(widget.client, task));
  }

  @override
  void dispose() {
    _closed = true;
    _stop();
    super.dispose();
  }

  Future<void> _start() async {
    if (_running || _closed) return;
    final client = widget.client;
    setState(() {
      _running = true;
      _result = null;
      _readings = null;
    });
    try {
      final started = await client.modelsBenchmark(
        key: widget.providerKey,
        model: widget.model,
        agent: widget.agent,
        goal: _goal,
      );
      final task = started['task'] as String;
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

  void _failed() {
    _stop();
    setState(() {
      _running = false;
      _result = const {'refused': 'failed'};
    });
  }

  Future<void> _poll(String task, int count) async {
    try {
      final status = await widget.client.tasksStatus(task: task);
      if (_task != task) return;
      if (status['state'] == 'running') {
        if (count % 3 == 0) unawaited(_monitor(task));
        _timer = Timer(
          const Duration(milliseconds: 400),
          () => _poll(task, count + 1),
        );
        return;
      }
      final result = status['result'];
      setState(() {
        _task = null;
        _running = false;
        _result = status['state'] == 'done' && result is Map
            ? result
            : const {'refused': 'failed'};
      });
    } catch (_) {
      if (_task == task) _failed();
    }
  }

  bool _requesting = false;
  Future<void> _monitor(String task) async {
    if (_requesting) return;
    _requesting = true;
    try {
      final monitor = await widget.client.modelsMonitor(
        key: widget.providerKey,
      );
      if (_task == task && monitor['current'] is Map) {
        setState(() => _readings = {'current': monitor['current']});
      }
    } catch (_) {
      // Sensors are optional. The core owns the temperature check.
    } finally {
      _requesting = false;
    }
  }

  VoidCallback? _draftAction(Map result) {
    if (_goal == 'session' ||
        widget.draftFor == null ||
        result['model'] != widget.model ||
        result['agent'] != widget.agent ||
        result['goal'] != _goal ||
        _goal == 'long_context' && result['documents_passed'] != true ||
        !_advice.containsKey(result['advice']) ||
        result['advice'] == 'incomplete') {
      return null;
    }
    for (final key in ['direct', 'agent_run', 'file_run']) {
      final row = result[key];
      if (row is! Map ||
          row['error'] == true ||
          row['correct'] != true ||
          key == 'file_run' && row['tool'] != true) {
        return null;
      }
    }
    return widget.draftFor!(widget.model, _goal);
  }

  Widget _report(Map result) {
    if (result.containsKey('refused')) {
      final message = _benchmarkRefusal(result['refused']);
      return Text(
        tr(message),
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
    }
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpace.sm,
        children: [
          _BenchmarkScores(result: result, tr: tr),
          const Divider(),
          Text(tr(_suggestion(result) ?? _advice['incomplete']!)),
          if (result['saved'] == false)
            Text(tr('The test finished, but its scores could not be saved.')),
          if (_draftAction(result) case final VoidCallback fill)
            FilledButton.tonal(
              key: const ValueKey('benchmark-draft'),
              onPressed: () {
                Navigator.pop(context);
                fill();
              },
              child: Text(tr('Use goal in draft')),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) {
        _closed = true;
        _stop();
      }
    },
    child: AlertDialog(
      scrollable: true,
      title: Text(tr('Benchmark')),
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
            Text(
              tr(
                _goal == 'session'
                    ? 'Compare the first reply with two follow-ups in one temporary session. Tools are off.'
                    : 'Compare the loaded model directly and through the Linux agent CLI. The test uses isolated settings, sample prompts and a temporary file.',
              ),
            ),
            Text(
              tr(
                'GPU load and temperature may rise. The test stops at the temperature limit.',
              ),
            ),
            Text(
              tr(
                'Test scores stay on this PC. Prompts and replies are never saved.',
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: _goal,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Goal')),
              items: [
                for (final e in _singleSetupGoals(widget.agent).entries)
                  DropdownMenuItem(value: e.key, child: Text(tr(e.value))),
              ],
              onChanged: _running
                  ? null
                  : (goal) {
                      if (goal != null && goal != _goal) {
                        setState(() {
                          _goal = goal;
                          _result = null;
                        });
                      }
                    },
            ),
            if (_goal == 'long_context')
              Text(
                tr(
                  'Check three codes in progressively longer sample documents, directly and through the agent. The test stops at the first missed code or context limit.',
                ),
              ),
            if (_running) ...[
              const LinearProgressIndicator(),
              if (_readings case final Map current)
                HardwareReadings(monitor: current, tr: tr),
            ],
            if (_result case final Map result) _report(result),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr(_running ? 'Cancel' : 'Close')),
        ),
        if (!_running)
          FilledButton(
            onPressed: _start,
            child: Text(tr(_result == null ? 'Run benchmark' : 'Test again')),
          ),
      ],
    ),
  );
}

/// Render live and stored scores identically. Suggestions and draft actions
/// belong to the caller because historical measurements can be out of date.
class _BenchmarkScores extends StatelessWidget {
  const _BenchmarkScores({required this.result, required this.tr});

  final Map result;
  final String Function(String) tr;

  @override
  Widget build(BuildContext context) {
    Widget scoreLine(String title, Map row) {
      final text = Theme.of(context).textTheme;
      final verdict = switch (row['correct']) {
        _ when row['error'] == true => 'Failed',
        true => 'Correct answer',
        false => 'Incorrect answer',
        _ => 'not known',
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: text.titleSmall),
          Text(
            [
              tr(verdict),
              if (row['input'] case final int tokens)
                "${tr('Tested input')} $tokens ${tr('tokens')}",
              if (row['ms'] case final num n) '${n.round()} ms',
              if (row['startup_ms'] case final int startup)
                "${tr('Agent startup')} $startup ms",
              if (row['first_ms'] case final num n)
                '${tr('First token')} ${n.round()} ms',
              if (row['tg'] case final num n)
                '${n.toStringAsFixed(1)} ${tr('tokens/s')}',
              if (row['tool'] case final bool used)
                tr(used ? 'File tool used' : 'File tool missing'),
            ].join(' · '),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpace.sm,
      children: [
        if (result['turns'] case final List turns)
          for (final (i, turn) in turns.indexed)
            if (turn is Map)
              scoreLine(
                i == 0 ? tr('First reply') : "${tr('Follow-up reply')} $i",
                turn,
              ),
        for (final (key, title) in const [
          ('direct', 'Direct request'),
          ('agent_run', 'Agent request'),
          ('file_run', 'File test'),
        ])
          if (result[key] case final Map row) scoreLine(tr(title), row),
        if (result['documents'] case final List samples) ...[
          for (final (index, sample) in samples.indexed)
            if (sample is Map) ...[
              const Divider(),
              Text(
                "${tr('Document sample')} ${index + 1}",
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (sample['direct'] case final Map row)
                scoreLine(tr('Direct request'), row),
              if (sample['agent_run'] case final Map row)
                scoreLine(tr('Agent request'), row),
            ],
          if (samples.isNotEmpty)
            Text(
              tr(
                'Only part of the context was tested. The full window remains unverified.',
              ),
            ),
        ],
      ],
    );
  }
}
