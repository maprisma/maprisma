part of 'provider_config_view.dart';

typedef _StrataComparison = ({int saved, List<int> targets, int target});

/// The worker reports actual prompt coverage separately from the requested
/// window. Keep this result in the panel only, never in the editable draft.
class _DraftTestCard extends StatelessWidget {
  const _DraftTestCard({
    required this.model,
    required this.ollama,
    required this.strata,
    required this.onTargetChanged,
    required this.gpu,
    required this.tr,
    required this.ready,
    required this.baselineReady,
    required this.comparing,
    required this.onTest,
    required this.onCompare,
    required this.onCancel,
    required this.progress,
    required this.monitor,
    required this.result,
  });

  final String model;
  final String? gpu;
  final String Function(String) tr;
  final _StrataComparison? strata;
  final ValueChanged<int?>? onTargetChanged;
  String get _baselineLabel => strata != null ? 'Saved context' : 'Current';
  String get _targetLabel => strata != null ? 'Test context' : 'Draft';
  final bool ollama, ready, baselineReady, comparing;
  final VoidCallback? onTest, onCompare, onCancel;
  final double? progress;
  final Map? monitor, result;

  static bool measured(Map? report) {
    if (report == null ||
        report['refused'] != null ||
        report['rounds'] != 3 ||
        report['complete'] is! bool) {
      return false;
    }
    final context = report['context'], tested = report['tested_tokens'];
    if (context is! int ||
        tested is! int ||
        tested <= 0 ||
        tested > context - 256) {
      return false;
    }
    for (final k in ['startup_ms', 'warm_ms', 'tokens_per_second']) {
      final n = report[k];
      if (n is! num || !n.isFinite || n < 0 || (n == 0 && k != 'startup_ms')) {
        return false;
      }
    }
    return true;
  }

  static bool complete(Map? row) =>
      measured(row) &&
      row!['complete'] == true &&
      row['tested_tokens'] == row['context'] - 256;

  static bool _validCodes(Map row) {
    final codes = row['retrieved'];
    return codes is List && codes.length == 3 && codes.every((v) => v is bool);
  }

  // Both workers report the tokenized input, which can be shorter than the
  // requested sample and never verifies the entire configured window.
  static bool validSampleRow(Map row, Object? expected, String provider) {
    final strata = provider == 'strata';
    return expected is int &&
        expected >= 2048 &&
        measured(row) &&
        row['context'] == expected &&
        row['device'] == (strata ? 'Strata GPU' : 'Ollama GPU') &&
        row['complete'] == false &&
        row['tested_tokens'] <= (strata ? 2048 : 32768) &&
        _validCodes(row);
  }

  // The comparison endpoint is opt-in. A single-test reply (for instance
  // from an older worker) cannot be interpreted as matched measurements.
  static bool validComparison(
    Map report,
    Object? baseline,
    Object? expected, {
    required String provider,
  }) {
    final current = report['current'], draft = report['draft'];
    if (current is! Map || draft is! Map) return false;
    if (provider == 'ollama' || provider == 'strata') {
      return validSampleRow(current, baseline, provider) &&
          validSampleRow(draft, expected, provider) &&
          current['tested_tokens'] == draft['tested_tokens'];
    }
    if (!measured(current) ||
        !measured(draft) ||
        current['context'] != baseline ||
        expected != null && draft['context'] != expected ||
        current['device'] != draft['device'] ||
        current['device'] is! String ||
        (current['device'] as String).trim().isEmpty) {
      return false;
    }
    final a = current['context'] as int, b = draft['context'] as int;
    if (a < 1024 || b < 1024) return false;
    final target = ((a < b ? a : b) - 256).clamp(0, 32768);
    for (final row in [current, draft]) {
      if (!_validCodes(row) ||
          row['tested_tokens'] != target ||
          row['complete'] != (target == row['context'] - 256)) {
        return false;
      }
    }
    return true;
  }

  static bool completedDraft(Map? result) {
    if (result?['draft'] case final Map draft) {
      return complete(draft) &&
          (draft['retrieved'] as List).every((v) => v == true);
    }
    return complete(result);
  }

  String _failure(Object? code) => tr(switch (code) {
    'unsupported' when strata == null =>
      'This draft contains unsupported settings.',
    'capacity' =>
      strata != null
          ? 'There is not enough memory to compare these contexts safely.'
          : 'There is not enough capacity to test this draft safely.',
    'changed' => 'The model or configuration changed. Read the settings again.',
    'sensors' => 'Temperature readings are unavailable. The test cannot start.',
    'thermal' ||
    'Temperature limit reached. Let the PC cool down before retrying.' =>
      'Temperature limit reached. Let the PC cool down before retrying.',
    'Another measurement is running' => 'Another measurement is running',
    'busy' => 'The provider is busy. Try again when it is idle.',
    _ =>
      strata != null
          ? 'The private server could not compare these contexts.'
          : 'The private server could not verify this draft.',
  });

  Widget _measurements(BuildContext context, Map? current, Map draft) {
    final theme = Theme.of(context);
    final warn = StatusColors.warnFor(context);
    final local = MaterialLocalizations.of(context);
    String tokens(int value) => '${local.formatDecimal(value)} ${tr('tokens')}';
    const positions = ['Near the start', 'In the middle', 'Near the end'];
    final rows = [?current, draft];
    final partial = rows.any((row) => !complete(row));
    int score(Map row) =>
        (row['retrieved'] as List).where((v) => v == true).length;
    final missed = rows.any((row) => score(row) != 3);
    TableRow line(
      String label,
      String Function(Map) value, {
      bool heading = false,
      Color? Function(Map)? color,
    }) {
      final emphasis = heading
          ? theme.textTheme.titleSmall
          : theme.textTheme.bodyMedium;
      Widget cell(String text, {Color? tone}) => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xs,
        ),
        child: Text(text, style: emphasis?.copyWith(color: tone)),
      );
      return TableRow(
        decoration: heading
            ? BoxDecoration(color: theme.colorScheme.surfaceContainerHighest)
            : null,
        children: [
          cell(label.isEmpty ? '' : tr(label)),
          for (final row in rows) cell(value(row), tone: color?.call(row)),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpace.sm,
      children: [
        Table(
          key: const ValueKey('config-draft-comparison'),
          columnWidths: const {0: FlexColumnWidth(1.3)},
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: [
            line(
              '',
              (row) =>
                  tr(identical(row, current) ? _baselineLabel : _targetLabel),
              heading: true,
            ),
            line('Context size (total)', (r) => tokens(r['context'])),
            line(
              'Tested input',
              (r) => [
                tokens(r['tested_tokens']),
                if (!complete(r)) tr('Partial'),
              ].join(' · '),
              color: (r) => complete(r) ? null : warn,
            ),
            line('Server startup', (r) => "${r['startup_ms'].round()} ms"),
            line('Median warm request', (r) => "${r['warm_ms'].round()} ms"),
            line(
              'Median generation speed',
              (r) =>
                  "${r['tokens_per_second'].toStringAsFixed(1)} ${tr('tokens/s')}",
            ),
            line(
              'Exact code retrieval',
              (r) => '${score(r)} / 3',
              heading: true,
            ),
            for (var i = 0; i < positions.length; i++)
              line(
                positions[i],
                (r) => tr(r['retrieved'][i] ? 'Passed' : 'Failed'),
                color: (r) => r['retrieved'][i]
                    ? StatusColors.okFor(context)
                    : theme.colorScheme.error,
              ),
          ],
        ),
        if (missed)
          Text(
            tr(
              'Some codes were missed. This test checks exact retrieval only.',
            ),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        if (partial)
          Text(
            tr(
              'Only part of the context was tested. The full window remains unverified.',
            ),
            style: TextStyle(color: warn),
          ),
      ],
    );
  }

  Widget _report(BuildContext context, Map result) {
    final row = result['draft'] as Map? ?? result;
    final current = result['current'] as Map?;
    if (row['cancelled'] == true) return Text(tr('Cancelled'));
    if (!measured(row)) {
      return Text(
        _failure(row['refused']),
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
    }
    String number(int n) => MaterialLocalizations.of(context).formatDecimal(n);
    Widget value(String key, String data) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr(key), style: Theme.of(context).textTheme.bodySmall),
        Text(data, style: Theme.of(context).textTheme.titleMedium),
      ],
    );
    final full = complete(row);
    final peaks = result['peaks'];
    const names = {
      'cpu_c': 'CPU',
      'gpu_c': 'GPU',
      'hotspot_c': 'GPU hotspot',
      'vram_c': 'Video memory temperature',
    };
    final temperatures = [
      if (peaks is Map)
        for (final entry in names.entries)
          if (peaks[entry.key] case final num n when n.isFinite)
            '${tr(entry.value)} ${n.toStringAsFixed(1)} °C',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpace.sm,
      children: [
        if (current == null && !ollama)
          Text(
            tr(
              full
                  ? 'Input target reached'
                  : 'Only part of the context was tested. The full window remains unverified.',
            ),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: full ? null : StatusColors.warnFor(context),
            ),
          ),
        if (row['device'] case final String device
            when !ollama && strata == null)
          value('GPU', [if (gpu?.isNotEmpty == true) gpu!, device].join(' · ')),
        if (current != null || ollama)
          _measurements(context, current, row)
        else
          Wrap(
            spacing: AppSpace.lg,
            runSpacing: AppSpace.sm,
            children: [
              value(
                'Tested input',
                "${number(row['tested_tokens'])} ${tr('tokens')}",
              ),
              value(
                'Draft context',
                "${number(row['context'])} ${tr('tokens')}",
              ),
              value('Server startup', "${row['startup_ms'].round()} ms"),
              value('Median warm request', "${row['warm_ms'].round()} ms"),
              value(
                'Median generation speed',
                "${row['tokens_per_second'].toStringAsFixed(1)} ${tr('tokens/s')}",
              ),
            ],
          ),
        if (temperatures.isNotEmpty)
          Text([tr('Peak readings'), ...temperatures].join(' · ')),
        if (strata == null)
          Text(
            tr(
              ollama
                  ? 'Ollama reports the measured input size. The test cannot confirm the GPU identity, cache type or Flash Attention.'
                  : 'The test reserves 256 tokens for the reply.',
            ),
          ),
      ],
    );
  }

  Widget _strataControls(BuildContext context, _StrataComparison sizes) {
    final local = MaterialLocalizations.of(context);
    String tokens(int n) => '${local.formatDecimal(n)} ${tr('tokens')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpace.sm,
      children: [
        Text(
          '${tr(_baselineLabel)} · ${tokens(sizes.saved)}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        DropdownButtonFormField<int>(
          key: ValueKey('strata-target-$model-${sizes.target}'),
          initialValue: sizes.target,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr(_targetLabel)),
          items: [
            for (final n in sizes.targets)
              DropdownMenuItem(value: n, child: Text(tokens(n))),
          ],
          onChanged: onTargetChanged,
        ),
        Text(
          tr(
            'Strata loads the local HIP build twice in private Bubblewrap sandboxes, one run at a time. This uses GPU memory and can raise temperatures.',
          ),
        ),
        Text(
          tr(
            'Both runs use one request at a time and reserve at least 3,072 MiB of video memory. These test settings leave the saved configuration unchanged.',
          ),
        ),
        Text(
          tr(
            'The test checks three hidden codes in the same sample of up to 2,048 tokens. The full context remains unverified.',
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => SectionCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpace.sm,
      children: [
        Text(model, style: Theme.of(context).textTheme.titleSmall),
        if (strata case final sizes?)
          _strataControls(context, sizes)
        else ...[
          if (ollama)
            Text(
              tr(
                'The test uses the selected model. Applying these settings affects all Ollama models.',
              ),
            ),
          Text(
            tr(
              ollama
                  ? 'Ollama runs in a private Bubblewrap sandbox with one model and one request at a time. This uses GPU memory and can raise temperatures.'
                  : 'A temporary private server loads this model with your draft settings and runs three warm requests. This uses GPU memory and can raise temperatures.',
            ),
          ),
          Text(
            tr(
              ollama
                  ? baselineReady
                        ? 'The comparison checks the same three hidden codes on both runs.'
                        : 'Comparison requires these limits in the saved settings and an explicit context of at least 2,048 tokens.'
                  : baselineReady
                  ? 'The comparison runs two private servers one at a time. Both use the same input with three hidden codes, up to 32,768 tokens or the smaller window minus 256.'
                  : 'Comparison requires a saved context of at least 1,024 tokens and one parallel request.',
            ),
          ),
          Text(tr('The test does not apply or approve settings.')),
          if (!ready)
            Text(
              tr(
                ollama
                    ? 'Set a context of at least 2,048 tokens, one loaded model and one parallel request.'
                    : 'Set a context size and one parallel request to test this draft.',
              ),
            ),
        ],
        if (onCancel != null) ...[
          if (comparing)
            Text(tr((progress ?? 0) < .5 ? _baselineLabel : _targetLabel)),
          LinearProgressIndicator(value: progress),
          if (progress != null) Text('${(progress! * 100).round()}%'),
          if (monitor case final Map current)
            HardwareReadings(monitor: current, tr: tr),
        ] else if (result case final Map row)
          _report(context, row),
        if (strata != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const ValueKey('strata-compare-contexts'),
              onPressed: onCancel ?? onCompare,
              icon: Icon(onCancel != null ? Icons.stop : Icons.compare_arrows),
              label: Text(tr(onCancel != null ? 'Cancel' : 'Compare contexts')),
            ),
          )
        else
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('config-test-draft'),
                onPressed: onCancel ?? onTest,
                icon: Icon(
                  onCancel == null ? Icons.science_outlined : Icons.stop,
                ),
                label: Text(tr(onCancel == null ? 'Test draft' : 'Cancel')),
              ),
              if (onCancel == null)
                OutlinedButton.icon(
                  key: const ValueKey('config-compare-draft'),
                  onPressed: onCompare,
                  icon: const Icon(Icons.compare_arrows),
                  label: Text(tr('Compare with current')),
                ),
            ],
          ),
      ],
    ),
  );
}
