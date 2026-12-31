part of 'provider_config_view.dart';

/// The worker reports actual prompt coverage separately from the requested
/// window. Keep this result in the panel only, never in the editable draft.
class _DraftTestCard extends StatelessWidget {
  const _DraftTestCard({
    required this.model,
    required this.gpu,
    required this.tr,
    required this.ready,
    required this.onTest,
    required this.onCancel,
    required this.progress,
    required this.monitor,
    required this.result,
  });

  final String model;
  final String? gpu;
  final String Function(String) tr;
  final bool ready;
  final VoidCallback? onTest, onCancel;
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

  String _failure(Object? code) => tr(switch (code) {
    'unsupported' => 'This draft contains unsupported settings.',
    'capacity' => 'There is not enough capacity to test this draft safely.',
    'changed' => 'The model or configuration changed. Read the settings again.',
    'sensors' => 'Temperature readings are unavailable. The test cannot start.',
    'thermal' ||
    'Temperature limit reached. Let the PC cool down before retrying.' =>
      'Temperature limit reached. Let the PC cool down before retrying.',
    'Another measurement is running' => 'Another measurement is running',
    'busy' => 'The provider is busy. Try again when it is idle.',
    _ => 'The private server could not verify this draft.',
  });

  Widget _report(BuildContext context, Map row) {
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
    final peaks = row['peaks'];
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
        if (row['device'] case final String device)
          value('GPU', [if (gpu?.isNotEmpty == true) gpu!, device].join(' · ')),
        Wrap(
          spacing: AppSpace.lg,
          runSpacing: AppSpace.sm,
          children: [
            value(
              'Tested input',
              "${number(row['tested_tokens'])} ${tr('tokens')}",
            ),
            value('Draft context', "${number(row['context'])} ${tr('tokens')}"),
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
        Text(tr('The test reserves 256 tokens for the reply.')),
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
        Text(
          tr(
            'A temporary private server loads this model with your draft settings and runs three warm requests. This uses GPU memory and can raise temperatures.',
          ),
        ),
        Text(tr('The test does not apply or approve settings.')),
        if (!ready)
          Text(
            tr(
              'Set a context size and one parallel request to test this draft.',
            ),
          ),
        if (onCancel != null) ...[
          LinearProgressIndicator(value: progress),
          if (progress != null) Text('${(progress! * 100).round()}%'),
          if (monitor case final Map current)
            HardwareReadings(monitor: current, tr: tr),
        ] else if (result case final Map row)
          _report(context, row),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            key: const ValueKey('config-test-draft'),
            onPressed: onCancel ?? onTest,
            icon: Icon(onCancel == null ? Icons.science_outlined : Icons.stop),
            label: Text(tr(onCancel == null ? 'Test draft' : 'Cancel')),
          ),
        ),
      ],
    ),
  );
}
