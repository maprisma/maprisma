import 'package:material_ui/material_ui.dart';
import 'app_look.dart';

const effortLabels = {'quick': 'Quick', 'normal': 'Normal', 'deep': 'Deep'};
const effortWarning =
    'This single test may use your online quota. Your default settings stay unchanged.';

/// Display only the current details snapshot. No account checks, model calls
/// or writes. Returning a preset opens a separate command review.
class OnlineAgentSetup extends StatefulWidget {
  const OnlineAgentSetup({
    super.key,
    required this.agent,
    required this.info,
    required this.tuning,
    required this.tr,
  });

  final Map<String, dynamic> agent;
  final Map<String, dynamic> info;
  final bool tuning;
  final String Function(String) tr;

  @override
  State<OnlineAgentSetup> createState() => _OnlineAgentSetupState();
}

class _OnlineAgentSetupState extends State<OnlineAgentSetup> {
  String _effort = 'normal';

  @override
  Widget build(BuildContext context) {
    final tr = widget.tr;
    final info = widget.info;
    final theme = Theme.of(context);
    final providers = {
      for (final p in (info['providers'] as List? ?? const []).whereType<Map>())
        if (p['active'] == true)
          if (p['name'] case final String name when name.trim().isNotEmpty)
            p['local'] == true
                ? '${name.trim()} (${tr('Local')})'
                : name.trim(),
    };
    final usage = [
      for (final (key, label) in const [
        ('today_prompts', 'Prompts'),
        ('today_tokens', 'Tokens'),
      ])
        if (info[key] case final int n when n >= 0) '${tr(label)} $n',
    ];
    Widget fact(String label, Object? value) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(
            tr(label),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: AppSpace.md),
        Expanded(
          flex: 3,
          child: Text(
            value is String && value.trim().isNotEmpty
                ? value
                : tr('not known'),
            style: theme.textTheme.titleSmall,
          ),
        ),
      ],
    );
    return AlertDialog(
      key: const ValueKey('online-agent-setup'),
      scrollable: true,
      title: Text(
        '${tr(widget.tuning ? 'Tuning' : 'Diagnostics')} · ${widget.agent['name']}',
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpace.md,
          children: [
            SectionCard(
              title: tr('Local observations'),
              child: Column(
                spacing: AppSpace.sm,
                children: [
                  fact('Version', widget.agent['version']),
                  fact('Model', info['model']),
                  fact('Provider', providers.join(', ')),
                  fact('Today', usage.join(' · ')),
                ],
              ),
            ),
            Text(
              tr('Local observations cannot confirm sign-in or connectivity.'),
            ),
            if (widget.tuning) ...[
              Text(tr('Reasoning'), style: theme.textTheme.titleMedium),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.xs,
                children: [
                  for (final option in effortLabels.entries)
                    ChoiceChip(
                      key: ValueKey('effort-${option.key}'),
                      label: Text(tr(option.value)),
                      selected: _effort == option.key,
                      onSelected: (_) => setState(() => _effort = option.key),
                    ),
                ],
              ),
              Text(
                tr(switch (_effort) {
                  'quick' => 'Use less reasoning for simple questions.',
                  'deep' => 'Allow more reasoning for complex tasks.',
                  _ => 'Balance speed and reasoning for everyday work.',
                }),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.info_outline, size: 19),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(child: Text(tr(effortWarning))),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Close')),
        ),
        if (widget.tuning)
          FilledButton(
            key: const ValueKey('effort-review'),
            onPressed: () => Navigator.pop(context, _effort),
            child: Text(tr('Review test')),
          ),
      ],
    );
  }
}
