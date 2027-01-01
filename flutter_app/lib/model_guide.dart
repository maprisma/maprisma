import 'package:material_ui/material_ui.dart';

class ModelGuide extends StatelessWidget {
  const ModelGuide({
    super.key,
    required this.runtime,
    required this.tr,
    required this.task,
    required this.onChanged,
    required this.onAsk,
    required this.hardware,
    required this.hasResults,
  });
  final Map<String, dynamic> runtime;
  final Map<String, dynamic>? hardware;
  final String Function(String) tr;
  final String task;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onAsk;
  final bool hasResults;

  static const tasks = {
    'general': 'General chat',
    'coding': 'Coding',
    'reasoning': 'Reasoning',
    'vision': 'Image understanding',
    'tools': 'Tool use',
    'writing': 'Writing',
  };

  @override
  Widget build(BuildContext context) {
    String size(String key) {
      final bytes = hardware?[key];
      return bytes is num && (bytes > 0 || key == 'ram_available' && bytes == 0)
          ? '${(bytes / (1 << 30)).toStringAsFixed(1)} GiB'
          : tr('Unknown');
    }

    final name = runtime['name'] ?? runtime['key'] ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!hasResults)
          Text(
            tr('What do you want to do?'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 235),
              child: DropdownButton<String>(
                isExpanded: true,
                itemHeight: null,
                key: const ValueKey('model-task'),
                value: task,
                items: [
                  for (final entry in tasks.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(tr(entry.value)),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) onChanged(value);
                },
              ),
            ),
            if (onAsk != null)
              OutlinedButton.icon(
                key: const ValueKey('model-ask'),
                icon: const Icon(Icons.auto_awesome, size: 16),
                label: Text(tr('Ask AI')),
                onPressed: () => onAsk!(
                  tr(
                        'Which local model suits {0} on this PC with {1}? Compare memory needs and quality, then offer a download for review.',
                      )
                      .replaceAll('{0}', tr(tasks[task]!))
                      .replaceAll('{1}', name.toString()),
                ),
              ),
          ],
        ),
        if (!hasResults) ...[
          Text(
            'RAM ${size("ram_total")} · ${tr("Available")} ${size("ram_available")} · VRAM ${size("vram_total")}',
          ),
          Text(
            tr(
              'Start with a 4-bit version. Leave memory for longer chats and other apps.',
            ),
          ),
          if (Theme.of(context).platform == TargetPlatform.linux)
            Text(
              tr(
                'Low on GPU memory? Strata can use system RAM for supported models. Run strata launch to see its catalog.',
              ),
            ),
        ],
      ],
    );
  }
}
