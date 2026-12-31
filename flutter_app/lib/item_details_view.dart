import 'package:flutter/material.dart';
import 'app_look.dart';
import 'task_card.dart';

/// The same passive details from the map and Discover. Opening a page never
/// starts a server, refreshes the tool list or runs a skill.
class ItemDetailsView extends StatelessWidget {
  const ItemDetailsView({
    super.key,
    required this.details,
    required this.tr,
    required this.onClose,
    this.access,
  });
  final Map<String, dynamic> details;
  final String Function(String) tr;
  final VoidCallback onClose;
  final Widget? access;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final tools = (details['tools'] as List? ?? const []).cast<List>();
    // Only details.mcp carries a server id. The tool list may be empty.
    final mcp = details['server'] is String || tools.isNotEmpty;
    final sections = (details['sections'] as List).cast<Map>();
    final hints = [
      (
        Icons.lightbulb_outline,
        mcp
            ? 'Use a tool for repeated access to an app or folder. For one invoice, try attaching just that file.'
            : 'Use a skill for repeated steps, like making the same monthly report. For a single task, try a prompt first.',
      ),
      (
        Icons.shield_outlined,
        mcp
            ? 'Check the command or address for each agent. Even local tools can send results to an online assistant.'
            : 'Every agent reading this folder can use its skills. Check SKILL.md for commands and review any scripts before use.',
      ),
    ];
    return TaskReview(
      title: Text('${details['title']}', style: text.titleLarge),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${details['intro']}', style: text.titleMedium),
          const SizedBox(height: AppSpace.sm),
          for (final (icon, hint) in hints)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    icon,
                    size: 20,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(child: Text(tr(hint))),
                ],
              ),
            ),
          ?access,
          if (mcp) ...[
            const Divider(),
            Text(tr('Tools'), style: text.titleSmall),
            Text(
              tr(
                tools.isEmpty
                    ? 'No saved tools. Open Connections to request a list. This can start a program or contact a service.'
                    : 'These descriptions came from the server at the last check. Access may have changed.',
              ),
            ),
            for (final t in tools)
              _DetailRow(label: '${t[0]}', value: '${t[1]}'),
          ],
          // Lead with the actual skills, then show who can use them.
          for (final section in mcp ? sections : sections.reversed) ...[
            const Divider(),
            Text('${section['heading']}', style: text.titleSmall),
            if ((section['rows'] as List).isEmpty) Text(tr('None')),
            for (final row in (section['rows'] as List).cast<List>())
              _DetailRow(
                label: '${row[0]}',
                value: '${row[1]}',
                hint: '${row[2]}',
              ),
          ],
          if ('${details['missing']}'.isNotEmpty) ...[
            const SizedBox(height: AppSpace.lg),
            Text('${details['missing_title']}', style: text.titleSmall),
            Text('${details['missing']}'),
          ],
        ],
      ),
      actions: const [],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value, this.hint = ''});

  final String label;
  final String value;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final name = Text(label, style: Theme.of(context).textTheme.labelLarge);
    final detail = SelectableText(value);
    return Tooltip(
      message: hint,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        child: LayoutBuilder(
          builder: (context, box) {
            if (value.isEmpty) return name;
            if (box.maxWidth < 440 ||
                MediaQuery.textScalerOf(context).scale(14) > 18) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [name, detail],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 160, child: name),
                const SizedBox(width: AppSpace.sm),
                Expanded(child: detail),
              ],
            );
          },
        ),
      ),
    );
  }
}
